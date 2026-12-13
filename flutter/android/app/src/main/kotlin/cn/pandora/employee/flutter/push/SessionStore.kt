package cn.pandora.employee.flutter.push

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.nio.charset.StandardCharsets
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.security.ProviderException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 只保存推送服务需要的会话材料：接口 origin 与 Bearer token。
 *
 * token 由本应用专属的 Android Keystore 密钥加密，明文不落盘、不打印；Flutter 侧在
 * 登录/刷新/退出时通过通道同步或清除它，服务重启后仍可自行恢复连接。
 */
internal class SessionStore(context: Context) {
    private val prefs: SharedPreferences =
        context.getSharedPreferences("pandora_push_session", Context.MODE_PRIVATE)

    fun restore(): String {
        val iv = prefs.getString("iv", "").orEmpty()
        val encrypted = prefs.getString("token", "").orEmpty()
        if (iv.isEmpty() || encrypted.isEmpty()) return ""
        return try {
            val key = key(create = false)
            if (key == null) {
                forget()
                return ""
            }
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(
                Cipher.DECRYPT_MODE,
                key,
                GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)),
            )
            cipher.updateAAD(AAD)
            val plain = cipher.doFinal(Base64.decode(encrypted, Base64.NO_WRAP))
            String(plain, StandardCharsets.UTF_8)
        } catch (_: GeneralSecurityException) {
            forget()
            ""
        } catch (_: java.io.IOException) {
            forget()
            ""
        } catch (_: IllegalArgumentException) {
            forget()
            ""
        } catch (_: ProviderException) {
            forget()
            ""
        }
    }

    fun restoreOrigin(): String = prefs.getString("origin", "").orEmpty()

    fun save(origin: String, token: String): Boolean {
        if (origin.isEmpty() || token.isEmpty()) return false
        return try {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, key(create = true))
            cipher.updateAAD(AAD)
            val encrypted = cipher.doFinal(token.toByteArray(StandardCharsets.UTF_8))
            prefs.edit()
                .putString("origin", origin)
                .putString("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
                .putString("token", Base64.encodeToString(encrypted, Base64.NO_WRAP))
                .commit()
        } catch (_: GeneralSecurityException) {
            forget()
            false
        } catch (_: java.io.IOException) {
            forget()
            false
        } catch (_: ProviderException) {
            forget()
            false
        }
    }

    fun forget() {
        prefs.edit().clear().commit()
    }

    private fun key(create: Boolean): SecretKey? {
        val store = KeyStore.getInstance("AndroidKeyStore")
        store.load(null)
        val existing = store.getKey(ALIAS, null) as? SecretKey
        if (existing != null || !create) return existing
        val keys = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        keys.init(
            KeyGenParameterSpec.Builder(
                ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build(),
        )
        return keys.generateKey()
    }

    private companion object {
        /** 与旧 Java 套壳的别名区分，避免同机升级时误读。 */
        const val ALIAS = "pandora.employee.flutter.push.session"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        val AAD: ByteArray =
            "cn.pandora.employee.flutter.push".toByteArray(StandardCharsets.UTF_8)
    }
}
