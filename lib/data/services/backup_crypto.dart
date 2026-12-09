import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../domain/models/backup_decrypt_exception.dart';

export '../../domain/models/backup_decrypt_exception.dart'
    show BackupDecryptException;

/// Envelope format version for encrypted backups. The plaintext payload
/// inside keeps its own `backupVersion` (3); the envelope wrapper is v4.
const backupEnvelopeVersion = 4;

const _envelopeFormat = 'habitscape-backup';
const _kdfAlgo = 'PBKDF2-HMAC-SHA256';
const _cipherAlgo = 'XCHACHA20_POLY1305';
const _saltBytes = 16;
const _keyBytes = 32;
const _nonceBytes = 24;
const _macBytes = 16;

/// Bounds on the PBKDF2 iteration count accepted from an untrusted envelope:
/// deriving with an attacker-chosen huge count would hang the import.
const _maxIterations = 2000000;

/// One encrypted backup: everything needed to re-derive the key and decrypt.
class BackupEnvelope {
  const BackupEnvelope({
    required this.iterations,
    required this.salt,
    required this.keyBytes,
    required this.nonce,
    required this.mac,
    required this.ciphertext,
  });

  final int iterations;
  final Uint8List salt;
  final int keyBytes;
  final Uint8List nonce;
  final Uint8List mac;
  final Uint8List ciphertext;

  Map<String, dynamic> toJson() => {
    'format': _envelopeFormat,
    'version': backupEnvelopeVersion,
    'encrypted': true,
    'kdf': {
      'algo': _kdfAlgo,
      'iterations': iterations,
      'salt': base64Encode(salt),
      'keyBytes': keyBytes,
    },
    'cipher': {
      'algo': _cipherAlgo,
      'nonce': base64Encode(nonce),
      'mac': base64Encode(mac),
    },
    'ciphertext': base64Encode(ciphertext),
  };

  /// Parses and validates an envelope. Any structural problem (wrong format,
  /// unsupported version/algorithm, bad base64, wrong field lengths, or an
  /// out-of-range iteration count) throws [BackupDecryptException] before
  /// any key derivation happens.
  factory BackupEnvelope.fromJson(Map<String, dynamic> json) {
    BackupDecryptException fail(String reason) =>
        BackupDecryptException('Некорректный зашифрованный файл: $reason');

    if (json['format'] != _envelopeFormat) {
      throw fail('неизвестный формат');
    }
    if (json['version'] != backupEnvelopeVersion) {
      throw fail('неподдерживаемая версия конверта');
    }
    final kdf = json['kdf'];
    final cipher = json['cipher'];
    if (kdf is! Map || cipher is! Map) {
      throw fail('нет параметров шифрования');
    }
    if (kdf['algo'] != _kdfAlgo || cipher['algo'] != _cipherAlgo) {
      throw fail('неподдерживаемые алгоритмы');
    }
    final iterations = kdf['iterations'];
    if (iterations is! int || iterations < 1 || iterations > _maxIterations) {
      throw fail('некорректное число итераций');
    }
    final keyBytes = kdf['keyBytes'];
    if (keyBytes != _keyBytes) {
      throw fail('некорректная длина ключа');
    }

    Uint8List decodeField(Object? value, String name) {
      if (value is! String) throw fail('поле $name');
      try {
        return Uint8List.fromList(base64Decode(value));
      } on FormatException {
        throw fail('поле $name не является base64');
      }
    }

    final salt = decodeField(kdf['salt'], 'salt');
    final nonce = decodeField(cipher['nonce'], 'nonce');
    final mac = decodeField(cipher['mac'], 'mac');
    final ciphertext = decodeField(json['ciphertext'], 'ciphertext');
    if (salt.length != _saltBytes) throw fail('длина соли');
    if (nonce.length != _nonceBytes) throw fail('длина nonce');
    if (mac.length != _macBytes) throw fail('длина MAC');

    return BackupEnvelope(
      iterations: iterations,
      salt: salt,
      keyBytes: keyBytes as int,
      nonce: nonce,
      mac: mac,
      ciphertext: ciphertext,
    );
  }

  BackupEnvelope copyWith({
    int? iterations,
    Uint8List? salt,
    int? keyBytes,
    Uint8List? nonce,
    Uint8List? mac,
    Uint8List? ciphertext,
  }) {
    return BackupEnvelope(
      iterations: iterations ?? this.iterations,
      salt: salt ?? this.salt,
      keyBytes: keyBytes ?? this.keyBytes,
      nonce: nonce ?? this.nonce,
      mac: mac ?? this.mac,
      ciphertext: ciphertext ?? this.ciphertext,
    );
  }
}

/// Encrypts/decrypts backup payloads with a user passphrase:
/// PBKDF2-HMAC-SHA256 derives a 32-byte key from passphrase + random salt,
/// XChaCha20-Poly1305 (AEAD) encrypts the payload.
///
/// The only file in the app that imports `package:cryptography`.
class BackupCrypto {
  BackupCrypto({this.iterations = 600000, Cryptography? cryptography})
    : _cryptography = cryptography ?? Cryptography.instance {
    if (iterations < 1 || iterations > _maxIterations) {
      throw ArgumentError.value(
        iterations,
        'iterations',
        'must be within 1..$_maxIterations',
      );
    }
  }

  /// PBKDF2 iteration count used for new envelopes. Tests inject a small
  /// value; decrypt always uses the count stored in the envelope.
  final int iterations;

  final Cryptography _cryptography;

  Future<BackupEnvelope> encrypt(Uint8List plaintext, String passphrase) async {
    if (passphrase.isEmpty) {
      throw ArgumentError.value(passphrase, 'passphrase', 'must not be empty');
    }
    final salt = _randomBytes(_saltBytes);
    final secretKey = await _deriveKey(
      passphrase,
      salt,
      iterations: iterations,
      keyBytes: _keyBytes,
    );
    final cipher = _cryptography.xchacha20Poly1305Aead();
    final box = await cipher.encrypt(
      plaintext,
      secretKey: secretKey,
      nonce: _randomBytes(_nonceBytes),
    );
    return BackupEnvelope(
      iterations: iterations,
      salt: salt,
      keyBytes: _keyBytes,
      nonce: Uint8List.fromList(box.nonce),
      mac: Uint8List.fromList(box.mac.bytes),
      ciphertext: Uint8List.fromList(box.cipherText),
    );
  }

  /// Decrypts [envelope]. Throws [BackupDecryptException] on a wrong
  /// passphrase or any tampering (AEAD authentication failure).
  Future<Uint8List> decrypt(BackupEnvelope envelope, String passphrase) async {
    // Re-validate before deriving: an envelope built by hand (not via
    // fromJson) must not be able to smuggle an absurd iteration count in.
    if (envelope.iterations < 1 || envelope.iterations > _maxIterations) {
      throw const BackupDecryptException('Некорректное число итераций');
    }
    if (passphrase.isEmpty) {
      throw const BackupDecryptException('Не указан пароль');
    }
    final secretKey = await _deriveKey(
      passphrase,
      envelope.salt,
      iterations: envelope.iterations,
      keyBytes: envelope.keyBytes,
    );
    final cipher = _cryptography.xchacha20Poly1305Aead();
    try {
      final clearText = await cipher.decrypt(
        SecretBox(
          envelope.ciphertext,
          nonce: envelope.nonce,
          mac: Mac(envelope.mac),
        ),
        secretKey: secretKey,
      );
      return Uint8List.fromList(clearText);
    } catch (_) {
      throw const BackupDecryptException(
        'Неверный пароль или повреждённый файл',
      );
    }
  }

  Future<SecretKey> _deriveKey(
    String passphrase,
    Uint8List salt, {
    required int iterations,
    required int keyBytes,
  }) {
    final pbkdf2 = _cryptography.pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: keyBytes * 8,
    );
    return pbkdf2.deriveKeyFromPassword(password: passphrase, nonce: salt);
  }

  /// Secure random bytes via the cryptography package's own generator
  /// (web crypto in browsers, `Random.secure()` elsewhere).
  static Uint8List _randomBytes(int length) =>
      Uint8List.fromList(SecretKeyData.random(length: length).bytes);
}
