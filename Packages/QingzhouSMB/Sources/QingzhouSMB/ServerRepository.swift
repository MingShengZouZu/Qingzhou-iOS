import Foundation
import Security
import Observation
import QingzhouCore

/// Hardware-backed Keychain credential storage for SMB server passwords.
public enum KeychainCredentialStore {
    private static let service = "com.qingzhou.smb.credentials"

    public static func savePassword(_ password: String, forServerId serverId: String) {
        deletePassword(forServerId: serverId)
        guard !password.isEmpty, let data = password.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverId,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    public static func loadPassword(forServerId serverId: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverId,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    public static func deletePassword(forServerId serverId: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverId,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Persistent SMB server list (metadata in UserDefaults, passwords strictly in Keychain).
@MainActor
@Observable
public final class ServerRepository {
    public static let shared = ServerRepository()

    public private(set) var servers: [SmbServer] = []
    private let storageKey = "qz_saved_smb_servers_v1"

    public init() {
        load()
    }

    public func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SmbServer].self, from: data) else {
            servers = []
            return
        }
        servers = decoded.map { srv in
            var copy = srv
            copy.password = KeychainCredentialStore.loadPassword(forServerId: srv.id)
            return copy
        }
    }

    public func upsert(_ server: SmbServer) {
        KeychainCredentialStore.savePassword(server.password, forServerId: server.id)
        if let idx = servers.firstIndex(where: { $0.id == server.id }) {
            servers[idx] = server
        } else {
            servers.insert(server, at: 0)
        }
        persistMetadata()
        DebugLogStore.shared.log(.info, tag: "ServerRepo", "保存服务器: \(server.name) (\(server.hostDisplay))")
    }

    public func delete(id: String) {
        KeychainCredentialStore.deletePassword(forServerId: id)
        servers.removeAll { $0.id == id }
        persistMetadata()
        DebugLogStore.shared.log(.info, tag: "ServerRepo", "删除服务器: \(id)")
    }

    public func deleteAll() {
        for srv in servers {
            KeychainCredentialStore.deletePassword(forServerId: srv.id)
        }
        servers.removeAll()
        UserDefaults.standard.removeObject(forKey: storageKey)
        SmbClientService.shared.invalidatePool()
        DebugLogStore.shared.log(.warn, tag: "ServerRepo", "已彻底清空全部服务器与 Keychain 凭据")
    }

    public func markConnected(id: String) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].lastConnectedAt = Int64(Date().timeIntervalSince1970 * 1000)
        persistMetadata()
    }

    private func persistMetadata() {
        // Strip passwords before writing JSON metadata to UserDefaults
        let sanitized = servers.map { srv -> SmbServer in
            var copy = srv
            copy.password = ""
            return copy
        }
        if let data = try? JSONEncoder().encode(sanitized) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
