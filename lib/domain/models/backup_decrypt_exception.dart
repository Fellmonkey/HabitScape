/// Thrown when an encrypted backup cannot be decrypted: the passphrase is
/// missing or wrong, or the envelope was tampered with / is malformed.
///
/// Lives in the domain (pure Dart, no crypto imports) so the backup flow can
/// catch it without the domain layer depending on `package:cryptography`;
/// the crypto service in the data layer throws it.
class BackupDecryptException implements Exception {
  const BackupDecryptException([
    this.message = 'Не удалось расшифровать резервную копию',
  ]);

  final String message;

  @override
  String toString() => 'BackupDecryptException: $message';
}
