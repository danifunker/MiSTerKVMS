package com.danifunker.misterkvms.model

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Secrets by name: encrypted with an AES key that lives in the Android
 * Keystore and never leaves it, and kept in the app's own storage, which
 * isn't backed up or moved to another phone (the manifest's data extraction
 * rules), as DeviceKeystore keeps device keys.
 */
internal class SealedPrefs(context: Context, file: String) {
    private val prefs = context.getSharedPreferences(file, Context.MODE_PRIVATE)

    /** "" if there is none. */
    fun load(name: String): String = runCatching {
        val sealed = Base64.decode(prefs.getString(name, null) ?: return "", Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION).apply {
            init(Cipher.DECRYPT_MODE, wrappingKey(), GCMParameterSpec(128, sealed, 0, IV_SIZE))
        }
        String(cipher.doFinal(sealed, IV_SIZE, sealed.size - IV_SIZE))
    }.getOrDefault("")

    /** Save (or, empty, delete). */
    fun save(name: String, secret: String) {
        if (secret.isEmpty()) {
            prefs.edit().remove(name).apply()
            return
        }
        runCatching {
            val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, wrappingKey()) }
            val sealed = cipher.iv + cipher.doFinal(secret.toByteArray())
            prefs.edit().putString(name, Base64.encodeToString(sealed, Base64.NO_WRAP)).commit()
        }
    }

    /** The AES key in the Keystore, made the first time it's needed. */
    private fun wrappingKey(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).apply { init(spec) }.generateKey()
    }

    private companion object {
        const val KEYSTORE = "AndroidKeyStore"
        // From when only JetKVM passwords were kept: renaming it would lose them.
        const val ALIAS = "misterkvms.jetkvm-passwords"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
    }
}
