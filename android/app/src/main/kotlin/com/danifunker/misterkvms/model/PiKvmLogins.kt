package com.danifunker.misterkvms.model

import android.content.Context
import com.danifunker.misterkvms.core.HostProfile
import com.danifunker.misterkvms.core.setPikvmCredentials

/**
 * PiKVM logins, one per PiKVM address, encrypted (SealedPrefs; the username,
 * a line break, the password). The core never stores them: it gets them in
 * memory with `setPikvmCredentials` before it opens a PiKVM (docs/PIKVM.md).
 */
class PiKvmLogins(context: Context) {
    data class Login(val user: String = DEFAULT_USER, val password: String = "")

    private val prefs = SealedPrefs(context, "pikvm-logins")

    fun load(address: String): Login {
        val text = prefs.load(key(address))
        if (!text.contains('\n')) return Login()
        return Login(text.substringBefore('\n'), text.substringAfter('\n'))
    }

    /** Save (or, without a password, delete) the login and hand it to the core. */
    fun save(address: String, user: String, password: String) {
        val name = user.trim().ifEmpty { DEFAULT_USER }
        prefs.save(key(address), if (password.isEmpty()) "" else "$name\n$password")
        setPikvmCredentials(key(address), name, password)
    }

    /** At start-up and when hosts change: the core gets every PiKVM login
     *  the hosts need. */
    fun handTo(profiles: List<HostProfile>) {
        profiles.mapNotNull { it.pikvmAddress }.toSet().forEach {
            val login = load(it)
            setPikvmCredentials(it, login.user, login.password)
        }
    }

    companion object {
        const val DEFAULT_USER = "admin"

        /** The key a PiKVM is filed under: its address, as the core keys it. */
        fun key(address: String): String {
            val a = address.trim()
            val scheme = listOf("pikvm-ssh://", "pikvm://", "https://", "http://").firstOrNull { a.startsWith(it, ignoreCase = true) }
            return a.substring(scheme?.length ?: 0).trimEnd('/').lowercase()
        }
    }
}

/** The PiKVM this host's video comes from directly (`pikvm://…`, or
 *  `pikvm-ssh://…` with its sound over SSH), if any. */
val HostProfile.pikvmAddress: String?
    get() = if (source == "local" && (localVideo.startsWith("pikvm://") || localVideo.startsWith("pikvm-ssh://"))) {
        PiKvmLogins.key(localVideo).ifEmpty { null }
    } else {
        null
    }
