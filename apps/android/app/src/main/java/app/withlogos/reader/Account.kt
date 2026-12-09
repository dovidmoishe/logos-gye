package app.withlogos.reader

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.IOException
import java.net.URL
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import java.net.HttpURLConnection

internal fun fields(vararg pairs: Pair<String, Any>) = JSONObject().apply { pairs.forEach { put(it.first, it.second) } }
internal fun JSONArray.objects() = List(length()) { getJSONObject(it) }
internal fun JSONArray.strings() = List(length()) { getString(it) }
internal val origin = BuildConfig.API_ORIGIN
internal class ApiError(val status: Int, message: String) : IOException(message)

internal object Api {
    fun request(path: String, body: JSONObject? = null, token: String? = null,
                method: String = if (body == null) "GET" else "POST"): Any {
        val c = URL("$origin/api/$path").openConnection() as HttpURLConnection
        try {
            c.instanceFollowRedirects = false
            c.connectTimeout = 12000
            c.readTimeout = 18000
            c.requestMethod = method
            c.useCaches = false
            if (token != null) c.setRequestProperty("Authorization", "Bearer $token")
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(body.toString().toByteArray()) }
            }
            val status = c.responseCode
            if (status !in 200..299) {
                val raw = c.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                val message = runCatching { JSONObject(raw).optString("message") }.getOrNull()
                throw ApiError(status, message?.takeIf { it.isNotBlank() } ?: "Request failed ($status). Try again.")
            }
            val raw = c.inputStream.bufferedReader().use { it.readText() }
            return if (raw.isBlank()) JSONObject() else JSONTokener(raw).nextValue()
        } finally { c.disconnect() }
    }
}

internal class Vault(context: Context) {
    private val prefs = context.getSharedPreferences("private-values", Context.MODE_PRIVATE)
    private companion object {
        @Synchronized fun key(): SecretKey {
            val alias = "logos.local.v1"
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            (store.getKey(alias, null) as? SecretKey)?.let { return it }
            return KeyGenerator.getInstance("AES", "AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            }.generateKey()
        }
    }
    fun get(name: String): String? {
        return try {
            decrypt(name)
        } catch (_: javax.crypto.AEADBadTagException) {
            // A restored or replaced device key cannot decrypt the old session.
            set(name, null)
            null
        }
    }
    private fun decrypt(name: String): String? {
        val raw = prefs.getString(name, null) ?: return null
        val (iv, data) = raw.split(".")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
        cipher.updateAAD(name.toByteArray())
        return String(cipher.doFinal(Base64.decode(data, Base64.NO_WRAP)), Charsets.UTF_8)
    }
    fun set(name: String, value: String?) {
        if (value == null) { prefs.edit().remove(name).apply(); return }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(name.toByteArray())
        val iv = Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
        val data = Base64.encodeToString(cipher.doFinal(value.toByteArray()), Base64.NO_WRAP)
        prefs.edit().putString(name, "$iv.$data").apply()
    }
}

internal class Account(context: Context) {
    val vault = Vault(context)
    private val prefs = context.getSharedPreferences("logos", Context.MODE_PRIVATE)
    @Volatile var session: JSONObject? = vault.get("session")?.let(::JSONObject)
        private set
    val active get() = session?.takeIf { it.getLong("expires_at") > System.currentTimeMillis() / 1000 }
    val email get() = active?.getJSONObject("user")?.getString("email")
    val owner get() = active?.getJSONObject("user")?.getString("id") ?: "guest"
    val token get() = active?.getString("access_token") ?: throw IOException("Sign in again to continue.")
    fun save(value: JSONObject?) {
        vault.set("session", value?.toString())
        session = value
    }
    fun request(path: String, body: JSONObject? = null, method: String = if (body == null) "GET" else "POST") =
        Api.request(path, body, token, method)
    @Synchronized fun installation(): String {
        val key = "installation.$owner"
        return prefs.getString(key, null) ?: UUID.randomUUID().toString().also { prefs.edit().putString(key, it).apply() }
    }
    fun connect(reconnect: Boolean = false): JSONObject {
        val id = installation()
        val payload = fields("installation" to id, "platform" to "android", "create" to (reconnect || !prefs.getBoolean("connected.$id", false)))
        vault.get("paired")?.let { payload.put("previous", JSONObject(it).getString("credential")) }
        val device = request("account/devices/connect", payload) as JSONObject
        prefs.edit().putBoolean("connected.$id", true).apply()
        return device
    }
}
