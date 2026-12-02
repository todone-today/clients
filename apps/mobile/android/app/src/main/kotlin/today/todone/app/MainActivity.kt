package today.todone.app

import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyPairGenerator
import java.security.spec.RSAKeyGenParameterSpec

class MainActivity : FlutterActivity() {
    // A new account's key pair (sdk crypto.ts newKeyPair): RSA 2048, e=65537, as SPKI and PKCS#8 DER, which is what
    // WebCrypto exports. Dart has no RSA; teams wrap their key to this public key.
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "todone/rsa").setMethodCallHandler { call, result ->
            if (call.method != "pair") return@setMethodCallHandler result.notImplemented()
            Thread {
                try {
                    val g = KeyPairGenerator.getInstance("RSA")
                    g.initialize(RSAKeyGenParameterSpec(2048, RSAKeyGenParameterSpec.F4))
                    val p = g.generateKeyPair()
                    val b = { x: ByteArray -> Base64.encodeToString(x, Base64.NO_WRAP) }
                    val out = listOf(b(p.public.encoded), b(p.private.encoded))
                    runOnUiThread { result.success(out) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("rsa", e.message, null) }
                }
            }.start()
        }
    }
}
