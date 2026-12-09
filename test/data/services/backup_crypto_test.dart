import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/data/services/backup_crypto.dart';

void main() {
  // Low iteration count keeps the test fast; the default stays at 600k.
  final crypto = BackupCrypto(iterations: 1000);
  final plain = Uint8List.fromList(utf8.encode('{"habits":"Бег"}'));

  test('round-trip: encrypt then decrypt returns the plaintext', () async {
    final envelope = await crypto.encrypt(plain, 'correct horse');

    final decrypted = await crypto.decrypt(envelope, 'correct horse');

    expect(decrypted, plain);
  });

  test('envelope JSON matches the v4 format', () async {
    final envelope = await crypto.encrypt(plain, 'correct horse');

    final json = envelope.toJson();
    expect(json['format'], 'habitscape-backup');
    expect(json['version'], 4);
    expect(json['encrypted'], isTrue);

    final kdf = json['kdf'] as Map<String, dynamic>;
    expect(kdf['algo'], 'PBKDF2-HMAC-SHA256');
    expect(kdf['iterations'], 1000);
    expect(base64Decode(kdf['salt'] as String), hasLength(16));
    expect(kdf['keyBytes'], 32);

    final cipher = json['cipher'] as Map<String, dynamic>;
    expect(cipher['algo'], 'XCHACHA20_POLY1305');
    expect(base64Decode(cipher['nonce'] as String), hasLength(24));
    expect(base64Decode(cipher['mac'] as String), hasLength(16));
    expect(json['ciphertext'], isA<String>());
  });

  test('envelope survives a JSON round-trip', () async {
    final envelope = await crypto.encrypt(plain, 'correct horse');
    final restored = BackupEnvelope.fromJson(
      jsonDecode(jsonEncode(envelope.toJson())) as Map<String, dynamic>,
    );

    expect(await crypto.decrypt(restored, 'correct horse'), plain);
  });

  test('wrong passphrase throws BackupDecryptException', () async {
    final envelope = await crypto.encrypt(plain, 'correct horse');

    await expectLater(
      crypto.decrypt(envelope, 'wrong passphrase'),
      throwsA(isA<BackupDecryptException>()),
    );
  });

  test('tampered ciphertext throws BackupDecryptException', () async {
    final envelope = await crypto.encrypt(plain, 'correct horse');
    final tamperedBytes = Uint8List.fromList(envelope.ciphertext)..[0] ^= 0xFF;
    final tampered = envelope.copyWith(ciphertext: tamperedBytes);

    await expectLater(
      crypto.decrypt(tampered, 'correct horse'),
      throwsA(isA<BackupDecryptException>()),
    );
  });

  test('two encryptions of the same plaintext differ', () async {
    final first = await crypto.encrypt(plain, 'correct horse');
    final second = await crypto.encrypt(plain, 'correct horse');

    expect(first.salt, isNot(second.salt));
    expect(first.nonce, isNot(second.nonce));
    expect(first.ciphertext, isNot(second.ciphertext));
  });

  test('out-of-range iteration counts are rejected before deriving', () async {
    expect(() => BackupCrypto(iterations: 0), throwsA(isA<ArgumentError>()));
    expect(
      () => BackupCrypto(iterations: 2000001),
      throwsA(isA<ArgumentError>()),
    );

    final envelope = await crypto.encrypt(plain, 'correct horse');
    await expectLater(
      crypto.decrypt(envelope.copyWith(iterations: 2000001), 'correct horse'),
      throwsA(isA<BackupDecryptException>()),
    );
  });

  test('malformed envelopes throw BackupDecryptException', () {
    expect(
      () => BackupEnvelope.fromJson({'format': 'other', 'version': 4}),
      throwsA(isA<BackupDecryptException>()),
    );
    expect(
      () => BackupEnvelope.fromJson({
        'format': 'habitscape-backup',
        'version': 3,
        'encrypted': true,
      }),
      throwsA(isA<BackupDecryptException>()),
    );
  });
}
