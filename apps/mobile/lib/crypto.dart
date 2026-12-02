// End-to-end encryption, byte-compatible with the web app (sdk/src/crypto.ts): lists encrypted here open on the
// web and the other way round. Only the parts a phone needs to sign in and read and write personal lists.
//
// password ──PBKDF2(salt, iter)──▶ master ──HKDF──▶ wrapKey ──unwraps──▶ account key ──opens──▶ lists
//                                     └──PBKDF2(password, 1)──▶ authHash (what's sent as the password)
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

final _aes = AesGcm.with256bits();
final _rand = Random.secure();

Uint8List _random(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _rand.nextInt(256)));

class Login {
  Login(this.authHash, this.wrapKey);
  final String authHash;
  final SecretKey wrapKey;
}

// The server says how many rounds; never fewer than it lets anyone set, so a bad server can't weaken the hash.
int checkedIterations(Object? iter) {
  if (iter is! int || iter < 100000 || iter > 10000000) {
    throw const FormatException("This account's key settings look wrong.");
  }
  return iter;
}

Future<SecretKey> _hkdf(List<int> ikm, String info) =>
    Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(ikm),
      nonce: Uint8List(32),
      info: utf8.encode(info),
    );

Future<Login> deriveLogin(String password, String salt, int iterations) async {
  final pw = utf8.encode(password);
  final master =
      await (await Pbkdf2(
            macAlgorithm: Hmac.sha256(),
            iterations: iterations,
            bits: 256,
          ).deriveKey(secretKey: SecretKey(pw), nonce: base64.decode(salt)))
          .extractBytes();
  final auth = await (await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 1,
    bits: 256,
  ).deriveKey(secretKey: SecretKey(master), nonce: pw)).extractBytes();
  return Login(base64.encode(auth), await _hkdf(master, 'todone wrap key'));
}

// "v1.<iv>.<ciphertext+tag>": AES-256-GCM, `aad` binding a blob to where it belongs (a list id).
Future<String> seal(SecretKey key, List<int> data, [String aad = '']) async {
  final iv = _random(12);
  final box = await _aes.encrypt(
    data,
    secretKey: key,
    nonce: iv,
    aad: utf8.encode(aad),
  );
  return 'v1.${base64.encode(iv)}.${base64.encode([...box.cipherText, ...box.mac.bytes])}';
}

Future<Uint8List> open(SecretKey key, String blob, [String aad = '']) async {
  final p = blob.split('.');
  if (p.length != 3 || p[0] != 'v1') {
    throw const FormatException('Not a todone encrypted blob');
  }
  final ct = base64.decode(p[2]);
  if (ct.length < 16) {
    throw const FormatException('Not a todone encrypted blob');
  }
  final box = SecretBox(
    ct.sublist(0, ct.length - 16),
    nonce: base64.decode(p[1]),
    mac: Mac(ct.sublist(ct.length - 16)),
  );
  return Uint8List.fromList(
    await _aes.decrypt(box, secretKey: key, aad: utf8.encode(aad)),
  );
}

Future<SecretKey> unwrapSymmetric(SecretKey wrapKey, String blob) async =>
    SecretKey(await open(wrapKey, blob));

// Lists: name, tasks and icon together in one blob, bound to the list's id.
Future<String> encryptList(
  SecretKey key,
  String id,
  Map<String, Object?> list,
) => seal(key, utf8.encode(jsonEncode(list)), 'list:$id');
Future<Map<String, dynamic>> decryptList(
  SecretKey key,
  String id,
  String blob,
) async =>
    jsonDecode(utf8.decode(await open(key, blob, 'list:$id')))
        as Map<String, dynamic>;

// ── Account keys: recovery key, new password, fingerprint (same formats as sdk/src/crypto.ts) ──

const kdfIterations = 600000;
String randomSalt() => base64.encode(_random(16));

// Recovery key: 32 random bytes as 13 groups of 4 base32 characters. Typing is forgiving.
const _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
String newRecoveryKey() {
  final bits = _random(32)
      .map((b) => b.toRadixString(2).padLeft(8, '0'))
      .join();
  final padded = bits.padRight((bits.length / 5).ceil() * 5, '0');
  final chars = [
    for (var i = 0; i < padded.length; i += 5)
      _b32[int.parse(padded.substring(i, i + 5), radix: 2)],
  ].join();
  return [
    for (var i = 0; i < chars.length; i += 4)
      chars.substring(i, min(i + 4, chars.length)),
  ].join('-');
}

Uint8List _recoveryBytes(String text) {
  final clean = text.toUpperCase().replaceAll(RegExp('[^A-Z2-7]'), '');
  if (clean.length != 52) {
    throw const FormatException('A recovery key has 52 letters and numbers');
  }
  final bits = clean
      .split('')
      .map((c) => _b32.indexOf(c).toRadixString(2).padLeft(5, '0'))
      .join()
      .substring(0, 256);
  return Uint8List.fromList([
    for (var i = 0; i < 256; i += 8)
      int.parse(bits.substring(i, i + 8), radix: 2),
  ]);
}

Future<SecretKey> recoveryWrapKey(String recoveryKey) =>
    _hkdf(_recoveryBytes(recoveryKey), 'todone recovery key');

Future<String> wrapSymmetric(SecretKey wrapKey, SecretKey key) async =>
    seal(wrapKey, await key.extractBytes());

// A new password (or passphrase): the same account key, wrapped by the new password's key.
Future<Map<String, Object>> rewrap(
  SecretKey accountKey,
  String password,
) async {
  final salt = randomSalt();
  final l = await deriveLogin(password, salt, kdfIterations);
  return {
    'authHash': l.authHash,
    'kdfSalt': salt,
    'kdfIter': kdfIterations,
    'wrappedKey': await wrapSymmetric(l.wrapKey, accountKey),
  };
}

// A new recovery key: the account key re-wrapped to it, and the key itself stored encrypted to show again later.
// Only the wrapped forms go to the server.
Future<
  ({String recoveryKey, String recoveryWrappedKey, String encryptedRecovery})
>
newRecovery(SecretKey accountKey) async {
  final k = newRecoveryKey();
  return (
    recoveryKey: k,
    recoveryWrappedKey: await wrapSymmetric(
      await recoveryWrapKey(k),
      accountKey,
    ),
    encryptedRecovery: await seal(accountKey, utf8.encode(k)),
  );
}

// A short, comparable phrase for a public key, as teammates see it.
Future<String> fingerprint(String publicKey) async {
  final h = (await Sha256().hash(base64.decode(publicKey))).bytes.sublist(0, 8);
  final hex = h.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)]
      .join('-');
}

// A new account (sdk crypto.ts newAccount): a fresh account key, wrapped by the password and by a new recovery key;
// the recovery key itself sealed to show again later; and the key pair teams use (`pair`: SPKI and PKCS#8 DER,
// base64, made by the platform). Only `keys` and `authHash` go to the server.
Future<
  ({
    String authHash,
    SecretKey accountKey,
    String recoveryKey,
    Map<String, Object> keys,
  })
>
newAccount(String password, (String, String) pair) async {
  final salt = randomSalt();
  final l = await deriveLogin(password, salt, kdfIterations);
  final accountKey = SecretKey(_random(32));
  final r = await newRecovery(accountKey);
  return (
    authHash: l.authHash,
    accountKey: accountKey,
    recoveryKey: r.recoveryKey,
    keys: <String, Object>{
      'kdfSalt': salt,
      'kdfIter': kdfIterations,
      'wrappedKey': await wrapSymmetric(l.wrapKey, accountKey),
      'recoveryWrappedKey': r.recoveryWrappedKey,
      'encryptedRecovery': r.encryptedRecovery,
      'publicKey': pair.$1,
      'wrappedPrivateKey': await seal(accountKey, base64.decode(pair.$2)),
    },
  );
}
