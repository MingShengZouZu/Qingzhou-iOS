import Foundation
import Observation
import QingzhouCore

@MainActor
@Observable
public final class FavoritesRepository {
    public static let shared = FavoritesRepository()

    public private(set) var favorites: [FavoriteFolder] = []
    private let storageKey = "qz_favorite_folders_v1"

    public init() {
        load()
    }

    public func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([FavoriteFolder].self, from: data) else {
            favorites = []
            return
        }
        favorites = decoded
    }

    public func isFavorite(serverId: String, shareName: String, path: String) -> Bool {
        let normalized = SmbPathUtils.normalize(path)
        return favorites.contains {
            $0.serverId == serverId &&
            $0.shareName == shareName &&
            $0.path == normalized
        }
    }

    public func toggle(server: SmbServer, shareName: String, path: String) {
        let normalized = SmbPathUtils.normalize(path)
        if let idx = favorites.firstIndex(where: {
            $0.serverId == server.id && $0.shareName == shareName && $0.path == normalized
        }) {
            favorites.remove(at: idx)
            DebugLogStore.shared.log(.info, tag: "Favorites", "取消收藏目录: /\(shareName)/\(normalized)")
        } else {
            let label = normalized.isEmpty ? shareName : (normalized.split(separator: "\\").last.map(String.init) ?? shareName)
            let fav = FavoriteFolder(
                serverId: server.id,
                serverName: server.name,
                shareName: shareName,
                path: normalized,
                label: label
            )
            favorites.insert(fav, at: 0)
            DebugLogStore.shared.log(.info, tag: "Favorites", "收藏目录: \(fav.displaySubpath)")
        }
        persist()
    }

    public func remove(id: String) {
        favorites.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
