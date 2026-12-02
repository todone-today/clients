// The app's encryption must match the web's byte for byte. web_vectors.json was made by sdk/src/crypto.ts
// (a fresh account at 100k rounds, and one encrypted list); these open it, and make blobs the web can open.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todone/crypto.dart';

void main() {
  final v = jsonDecode(File('test/web_vectors.json').readAsStringSync()) as Map<String, dynamic>;
  final keys = v['keys'] as Map<String, dynamic>;

  test('derives the same sign-in hash as the web and opens the account key and a list', () async {
    final l = await deriveLogin(v['password'] as String, keys['kdfSalt'] as String, keys['kdfIter'] as int);
    expect(l.authHash, v['authHash']);
    final account = await unwrapSymmetric(l.wrapKey, keys['wrappedKey'] as String);
    final list = await decryptList(account, v['listId'] as String, v['listBlob'] as String);
    expect(list['name'], 'Groceries ✓');
    expect(list['icon'], 'cart');
    expect((list['tasks'] as List).first['title'], 'Milk');
    // The recovery key, stored encrypted to the account key, reads back as the web made it.
    expect(utf8.decode(await open(account, keys['encryptedRecovery'] as String)), v['recoveryKey']);
  });

  test('a list encrypted here round-trips, and is bound to its id', () async {
    final key = SecretKey(List.generate(32, (i) => i));
    final blob = await encryptList(key, 'list-one-123', {'name': 'Trip', 'tasks': []});
    expect(blob, startsWith('v1.'));
    expect((await decryptList(key, 'list-one-123', blob))['name'], 'Trip');
    await expectLater(decryptList(key, 'list-two-456', blob), throwsA(anything));
  });

  test('refuses key settings a bad server could use to weaken the hash', () {
    expect(() => checkedIterations(1), throwsFormatException);
    expect(() => checkedIterations('600000'), throwsFormatException);
    expect(checkedIterations(600000), 600000);
  });

  test('the recovery key and fingerprint match the web', () async {
    final l = await deriveLogin(v['password'] as String, keys['kdfSalt'] as String, keys['kdfIter'] as int);
    final viaPassword = await (await unwrapSymmetric(l.wrapKey, keys['wrappedKey'] as String)).extractBytes();
    final viaRecovery = await (await unwrapSymmetric(await recoveryWrapKey(v['recoveryKey'] as String), keys['recoveryWrappedKey'] as String)).extractBytes();
    expect(viaRecovery, viaPassword);
    expect(await fingerprint(keys['publicKey'] as String), 'd662-7ed4-e38e-b635');
    expect(newRecoveryKey(), matches(RegExp(r'^([A-Z2-7]{4}-){12}[A-Z2-7]{4}$')));
  });

  test('a new account opens with its password and its recovery key', () async {
    final a = await newAccount('correct horse', ('PUB', base64.encode([1, 2, 3])));
    final k = a.keys;
    final l = await deriveLogin('correct horse', k['kdfSalt'] as String, k['kdfIter'] as int);
    expect(l.authHash, a.authHash);
    final want = await a.accountKey.extractBytes();
    expect(await (await unwrapSymmetric(l.wrapKey, k['wrappedKey'] as String)).extractBytes(), want);
    final r = await unwrapSymmetric(await recoveryWrapKey(a.recoveryKey), k['recoveryWrappedKey'] as String);
    expect(await r.extractBytes(), want);
    expect(utf8.decode(await open(a.accountKey, k['encryptedRecovery'] as String)), a.recoveryKey);
    expect(await open(a.accountKey, k['wrappedPrivateKey'] as String), [1, 2, 3]);
    expect(k['publicKey'], 'PUB');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
