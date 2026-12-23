package com.danifunker.misterkvms.model

import android.content.Context
import com.danifunker.misterkvms.core.HostProfile
import com.danifunker.misterkvms.core.setJetkvmPassword

/**
 * JetKVM passwords, one per JetKVM address, encrypted (SealedPrefs). The
 * core never stores them: it gets them in memory with `setJetkvmPassword`
 * before it opens a JetKVM (docs/JETKVM.md).
 */
class JetKvmPasswords(context: Context) {
    private val prefs = SealedPrefs(context, "jetkvm-passwords")

    fun load(address: String): String = prefs.load(key(address))

    /** Save (or, empty, delete) the password and hand it to the core. */
    fun save(address: String, password: String) {
        prefs.save(key(address), password)
        setJetkvmPassword(key(address), password)
    }

    /** At start-up and when hosts change: the core gets every JetKVM
     *  password the hosts need. */
    fun handTo(profiles: List<HostProfile>) {
        profiles.mapNotNull { it.jetkvmAddress }.toSet().forEach { setJetkvmPassword(it, load(it)) }
    }

    companion object {
        /** The key a JetKVM is filed under: its address, as the core keys it. */
        fun key(address: String): String {
            var a = address.trim()
            for (p in listOf("jetkvm://", "http://")) if (a.startsWith(p, ignoreCase = true)) a = a.substring(p.length)
            return a.trimEnd('/').lowercase()
        }
    }
}

/** The JetKVM this host's video comes from directly (`jetkvm://…`), if any. */
val HostProfile.jetkvmAddress: String?
    get() = if (source == "local" && localVideo.startsWith("jetkvm://")) JetKvmPasswords.key(localVideo).ifEmpty { null } else null
