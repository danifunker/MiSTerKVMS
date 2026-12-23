import Foundation
import Security

/// PiKVM logins, in this iPhone's Keychain (one item per PiKVM address: the
/// username, a line break, the password). The core never stores them: it
/// gets them in memory with `setPikvmCredentials` before it opens a PiKVM
/// (docs/PIKVM.md).
struct PiKVMLogin: Equatable {
    var user = "admin"
    var password = ""

    private static let service = "MiSTerKVMS PiKVM"

    /// The key a PiKVM is filed under: its address, as the core keys it.
    static func key(_ address: String) -> String {
        var a = address.trimmingCharacters(in: .whitespaces)
        for prefix in ["pikvm-ssh://", "pikvm://", "https://", "http://"] where a.lowercased().hasPrefix(prefix) {
            a.removeFirst(prefix.count)
            break
        }
        while a.hasSuffix("/") { a.removeLast() }
        return a.lowercased()
    }

    private static func item(_ address: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key(address),
        ]
    }

    static func load(_ address: String) -> PiKVMLogin {
        var query = item(address)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data, let text = String(data: data, encoding: .utf8),
              let split = text.firstIndex(of: "\n") else { return PiKVMLogin() }
        return PiKVMLogin(user: String(text[..<split]), password: String(text[text.index(after: split)...]))
    }

    /// Save (or, without a password, delete) the login and hand it to the core.
    func save(for address: String) {
        let name = user.trimmingCharacters(in: .whitespacesAndNewlines)
        let login = PiKVMLogin(user: name.isEmpty ? "admin" : name, password: password)
        let item = Self.item(address)
        SecItemDelete(item as CFDictionary)
        if !password.isEmpty {
            var new = item
            new[kSecValueData as String] = Data("\(login.user)\n\(login.password)".utf8)
            // This device only: not in iCloud Keychain or backups to other devices.
            new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(new as CFDictionary, nil)
        }
        login.hand(for: address)
    }

    private func hand(for address: String) {
        setPikvmCredentials(address: Self.key(address), user: user, password: password)
    }

    /// At start-up and when hosts change: the core gets every PiKVM login
    /// the hosts need.
    static func hand(to profiles: [HostProfile]) {
        for address in Set(profiles.compactMap(\.pikvmAddress)) {
            load(address).hand(for: address)
        }
    }
}

extension HostProfile {
    /// The PiKVM this host's video comes from directly (`pikvm://…`, or
    /// `pikvm-ssh://…` with its sound over SSH), if any.
    var pikvmAddress: String? {
        guard source == "local", localVideo.hasPrefix("pikvm://") || localVideo.hasPrefix("pikvm-ssh://") else { return nil }
        let a = PiKVMLogin.key(localVideo)
        return a.isEmpty ? nil : a
    }

    /// "JetKVM 192.168.1.60" or "PiKVM …", when the video comes from one.
    var kvmName: String? {
        jetkvmAddress.map { "JetKVM \($0)" } ?? pikvmAddress.map { "PiKVM \($0)" }
    }
}
