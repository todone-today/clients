// Signing in and staying signed in. The password never leaves the phone: it derives the hash sent to sign in and
// the key that unwraps the account key, exactly as on the web. The account key and the session cookie are kept in
// the phone's secure storage (Android Keystore), so the app opens unlocked until you sign out.
import 'dart:convert';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'crypto.dart' as c;

class Session extends ChangeNotifier {
  Session() : api = Api({}) {
    api.onCookies = () =>
        _store.write(key: 'cookies', value: jsonEncode(api.cookies));
  }

  static const _store = FlutterSecureStorage(aOptions: AndroidOptions());
  final Api api;
  SecretKey? accountKey;
  String? userId;
  String? email;
  String? name;
  Map<String, dynamic> user = {}; // name, email, emailVerified, image, createdAt (as Better Auth returns it)
  Map<String, dynamic> config =
      {}; // the server's /config: ai, verifiesEmail, billing…
  bool ready = false; // finished reading secure storage

  bool get signedIn => accountKey != null && userId != null;

  Future<void> restore() async {
    try {
      final all = await _store.readAll();
      if (all['cookies'] != null) {
        api.cookies = (jsonDecode(all['cookies']!) as Map)
            .cast<String, String>();
      }
      if (all['accountKey'] != null && all['userId'] != null) {
        accountKey = SecretKey(base64.decode(all['accountKey']!));
        userId = all['userId'];
        email = all['email'];
        name = all['name'];
        if (all['user'] != null) {
          user = (jsonDecode(all['user']!) as Map).cast<String, dynamic>();
        }
      }
    } catch (_) {
      // unreadable store (e.g. restored to another phone): start signed out
      await _store.deleteAll();
    }
    ready = true;
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    email = email.trim().toLowerCase();
    final pre = await api.call('POST', '/prelogin', {'email': email}) as Map;
    if (pre['legacy'] == true) {
      throw ApiError(
        'Sign in on todone.today once to finish setting up encryption, then come back.',
      );
    }
    final salt = pre['salt'] as String?;
    if (salt == null) throw ApiError("That email or password isn't right.");
    final iter = c.checkedIterations(pre['iterations'] ?? 600000);
    // 600k rounds of PBKDF2 take a moment: done off the UI thread so the spinner keeps turning.
    final (authHash, wrapBytes) = await Isolate.run(() async {
      final l = await c.deriveLogin(password, salt, iter);
      return (l.authHash, await l.wrapKey.extractBytes());
    });
    final Map res;
    try {
      res = await api.call('POST', '/auth/sign-in/email', {
        'email': email,
        'password': authHash,
      }) as Map;
    } on ApiError catch (e) {
      if (e.status == 403) {
        throw ApiError(
          'Confirm your email first: open the link we sent you, then sign in.',
        );
      }
      if (e.status == 401) {
        throw ApiError("That email or password isn't right.");
      }
      rethrow;
    }
    final user = (res['user'] as Map).cast<String, dynamic>();
    final keys = await api.call('GET', '/keys') as Map;
    final SecretKey key;
    try {
      key = await c.unwrapSymmetric(
        SecretKey(wrapBytes),
        keys['wrappedKey'] as String,
      );
    } catch (_) {
      throw ApiError("That password isn't right.");
    }
    await _keep(user, key, email);
  }

  Future<void> _keep(
    Map<String, dynamic> user,
    SecretKey key,
    String email,
  ) async {
    accountKey = key;
    userId = user['id'] as String;
    this.email = email;
    name = user['name'] as String?;
    this.user = user;
    await _store.write(key: 'user', value: jsonEncode(user));
    await _store.write(
      key: 'accountKey',
      value: base64.encode(await key.extractBytes()),
    );
    await _store.write(key: 'userId', value: userId);
    await _store.write(key: 'email', value: email);
    await _store.write(key: 'name', value: name ?? '');
    notifyListeners();
  }

  // Making an account here, as the web's sign-up does: keys made on this phone, only wrapped forms sent. It's
  // usable straight away (the email is confirmed within 7 days). Returns the recovery key to show once; the app
  // opens when `enter` is called after it's been saved.
  ({Map<String, dynamic> user, SecretKey key, String email})? _pending;
  static const _rsa = MethodChannel('todone/rsa');
  Future<String> signUp(String email, String password) async {
    email = email.trim().toLowerCase();
    final pair = (await _rsa.invokeListMethod<String>('pair'))!;
    // 600k rounds of PBKDF2: off the UI thread.
    final (authHash, keyBytes, recoveryKey, keys) = await Isolate.run(() async {
      final a = await c.newAccount(password, (pair[0], pair[1]));
      return (
        a.authHash,
        await a.accountKey.extractBytes(),
        a.recoveryKey,
        a.keys,
      );
    });
    final Map res;
    try {
      res = await api.call('POST', '/auth/sign-up/email', {
        'email': email,
        'password': authHash,
        'name': email.split('@').first, // changeable in Account, as on the web
        'callbackURL': '/app',
        ...keys,
      }) as Map;
    } on ApiError catch (e) {
      if (e.status == 422 || e.message.toLowerCase().contains('exist')) {
        throw ApiError('That email already has an account. Sign in instead.');
      }
      rethrow;
    }
    _pending = (
      user: (res['user'] as Map).cast<String, dynamic>(),
      key: SecretKey(keyBytes),
      email: email,
    );
    return recoveryKey;
  }

  Future<void> enter() async {
    final p = _pending;
    _pending = null;
    if (p != null) await _keep(p.user, p.key, p.email);
  }

  // Forgot password: the server emails a link to the web app's reset page (it needs the recovery key there). The
  // same answer whether or not the email has an account.
  Future<void> requestReset(String email) => api.call(
    'POST',
    '/auth/request-password-reset',
    {'email': email.trim().toLowerCase(), 'redirectTo': '/reset-password'},
  );

  // Who's signed in, fresh from the server (name changes, email confirmed); and what the server offers.
  Future<void> refreshUser() async {
    try {
      final r = await api.call('GET', '/auth/get-session') as Map?;
      if (r?['user'] is Map) {
        user = (r!['user'] as Map).cast<String, dynamic>();
        name = user['name'] as String?;
        await _store.write(key: 'user', value: jsonEncode(user));
      }
      config = ((await api.call('GET', '/config')) as Map)
          .cast<String, dynamic>();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setName(String n) async {
    await api.call('POST', '/auth/update-user', {'name': n.trim()});
    await refreshUser();
  }

  Future<void> resendConfirmation() => api.call(
    'POST',
    '/auth/send-verification-email',
    {'email': email, 'callbackURL': '/app'},
  );

  // The password's sign-in hash and wrap key, from this account's own salt (never fewer rounds than allowed).
  Future<c.Login> _derive(String password) async {
    final pre = await api.call('POST', '/prelogin', {'email': email}) as Map;
    if (pre['legacy'] == true || pre['salt'] == null) {
      throw ApiError('Sign in on todone.today once first.');
    }
    final salt = pre['salt'] as String;
    final iter = c.checkedIterations(pre['iterations'] ?? 600000);
    final (hash, wrap) = await Isolate.run(() async {
      final l = await c.deriveLogin(password, salt, iter);
      return (l.authHash, await l.wrapKey.extractBytes());
    });
    return c.Login(hash, SecretKey(wrap));
  }

  Future<(c.Login, SecretKey, Map)> _unlock(
    String password,
    String wrong,
  ) async {
    final d = await _derive(password);
    final keys = await api.call('GET', '/keys') as Map;
    try {
      return (
        d,
        await c.unwrapSymmetric(d.wrapKey, keys['wrappedKey'] as String),
        keys,
      );
    } catch (_) {
      throw ApiError(wrong);
    }
  }

  // Change password: the account key re-wrapped with the new one; nothing is re-encrypted.
  Future<void> changePassword(String current, String next) async {
    final (d, key, _) = await _unlock(
      current,
      "Your current password isn't right.",
    );
    final raw = await key.extractBytes();
    final r = await Isolate.run(
      () => c.rewrap(SecretKey(raw), next),
    ); // 600k rounds: off the UI thread
    await api.call('POST', '/keys/password', {
      'currentAuthHash': d.authHash,
      ...r,
    });
  }

  Future<String> showRecovery(String password) async {
    final (_, key, keys) = await _unlock(
      password,
      "That password isn't right.",
    );
    return utf8.decode(await c.open(key, keys['encryptedRecovery'] as String));
  }

  Future<String> makeRecovery(String password) async {
    final (d, key, _) = await _unlock(password, "That password isn't right.");
    final r = await c.newRecovery(key);
    await api.call('POST', '/keys/recovery-key', {
      'currentAuthHash': d.authHash,
      'recoveryWrappedKey': r.recoveryWrappedKey,
      'encryptedRecovery': r.encryptedRecovery,
    });
    return r.recoveryKey;
  }

  Future<String?> myFingerprint() async {
    final keys = await api.call('GET', '/keys') as Map;
    final pub = keys['publicKey'] as String?;
    return pub == null ? null : c.fingerprint(pub);
  }

  // Deletes the account for good: the server checks the password's sign-in hash, as at sign-in.
  Future<void> deleteAccount(String password) async {
    final d = await _derive(password);
    await api.call('POST', '/auth/delete-user', {'password': d.authHash});
    await _forget();
  }

  Future<void> _forget() async {
    api.cookies = {};
    accountKey = null;
    userId = null;
    user = {};
    await _store.deleteAll();
    notifyListeners();
  }

  Future<void> signOut() async {
    await api.call('POST', '/auth/sign-out', {}).catchError((_) => null);
    await _forget();
  }
}
