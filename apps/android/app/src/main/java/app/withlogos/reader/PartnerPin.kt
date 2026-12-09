package app.withlogos.reader

import android.app.AlertDialog
import android.text.InputFilter
import android.text.InputType
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.LinearLayout
import org.json.JSONObject
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec
import android.util.Base64

internal class PartnerPin(private val ui: ReaderActivity) {
    private val key = "protection.partnerPin"
    private val vault get() = ui.account.vault
    val enabled get() = vault.get(key) != null

    private fun digest(value: String, salt: String): ByteArray {
        val spec = PBEKeySpec(value.toCharArray(), Base64.decode(salt, Base64.NO_WRAP), 210000, 256)
        return try { SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded }
        finally { spec.clearPassword() }
    }
    private fun encode(value: ByteArray) = Base64.encodeToString(value, Base64.NO_WRAP)
    private fun random(size: Int) = ByteArray(size).also { SecureRandom().nextBytes(it) }
    private fun field(hintText: String, numeric: Boolean) = EditText(ui).apply {
        hint = hintText
        isSingleLine = true
        inputType = if (numeric) InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
                    else InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        filters = arrayOf(InputFilter.LengthFilter(if (numeric) 8 else 32))
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        isSaveEnabled = false
    }
    private fun show(dialog: AlertDialog.Builder) {
        val window = dialog.create()
        window.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        window.show()
    }
    fun setup() {
        if (enabled) return
        val recovery = random(10).joinToString("") { "%02x".format(it) }.chunked(5).joinToString("-")
        show(AlertDialog.Builder(ui).setTitle("Save your recovery code")
            .setMessage("Write this code down and keep it somewhere safe. It can remove the partner PIN on this phone. Android Settings and uninstall remain available.\n\n$recovery")
            .setNegativeButton("Cancel", null).setPositiveButton("I saved it") { _, _ -> choose(recovery) })
    }
    private fun choose(recovery: String) {
        val pin = field("6–8 digit PIN", true)
        val repeat = field("Confirm PIN", true)
        val form = LinearLayout(ui).apply { orientation = LinearLayout.VERTICAL; addView(pin); addView(repeat) }
        show(AlertDialog.Builder(ui).setTitle("Hand the phone to your partner")
            .setMessage("Choose a PIN for removing filters and loosening app or website boundaries on this phone.")
            .setView(form).setNegativeButton("Cancel", null).setPositiveButton("Save PIN") { _, _ ->
                val value = pin.text.toString()
                if (!value.matches(Regex("[0-9]{6,8}")) || value != repeat.text.toString()) {
                    ui.notice("Enter the same 6–8 digit PIN twice.")
                } else ui.load({
                    val salt = encode(random(16))
                    fields("salt" to salt, "pin" to encode(digest(value, salt)),
                        "recovery" to encode(digest(recovery.replace("-", ""), salt))).toString()
                }) { record -> vault.set(key, record); ui.show(ui.page) }
            })
    }
    fun remove() = guard { vault.set(key, null); ui.show(ui.page) }

    fun guard(action: () -> Unit) {
        val saved = vault.get(key) ?: return action()
        val pin = field("Partner PIN", true)
        show(AlertDialog.Builder(ui).setTitle("Enter partner PIN").setView(pin)
            .setNegativeButton("Cancel", null).setNeutralButton("Use recovery code") { _, _ -> recover(saved) }
            .setPositiveButton("Continue") { _, _ -> verify(saved, pin.text.toString(), false, action) })
    }
    private fun recover(saved: String) {
        val code = field("Recovery code", false)
        show(AlertDialog.Builder(ui).setTitle("Recover access")
            .setMessage("Your recovery code removes the PIN. Your filter and selections stay enabled.")
            .setView(code).setNegativeButton("Cancel", null).setPositiveButton("Remove PIN") { _, _ ->
                verify(saved, code.text.toString().trim().lowercase().replace("-", ""), true) {
                    vault.set(key, null); ui.show(ui.page); ui.notice("Partner PIN removed.")
                }
            })
    }
    private fun verify(saved: String, value: String, recovery: Boolean, action: () -> Unit) {
        val record = JSONObject(saved)
        if (!recovery && record.optLong("retryAt") > System.currentTimeMillis()) {
            ui.notice("Try the PIN again in five minutes, or use your recovery code.")
            return
        }
        ui.load({
            MessageDigest.isEqual(digest(value, record.getString("salt")),
                Base64.decode(record.getString(if (recovery) "recovery" else "pin"), Base64.NO_WRAP))
        }) { matches ->
            if (vault.get(key) != saved) return@load
            if (matches) {
                record.remove("attempts"); record.remove("retryAt")
                vault.set(key, record.toString())
                action()
            } else {
                if (!recovery) {
                    val attempts = record.optInt("attempts") + 1
                    record.put("attempts", attempts % 5)
                    if (attempts % 5 == 0) record.put("retryAt", System.currentTimeMillis() + 300000)
                    vault.set(key, record.toString())
                }
                ui.notice(if (recovery) "Recovery code did not match." else "PIN did not match.")
            }
        }
    }
}
