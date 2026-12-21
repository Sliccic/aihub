import Foundation

/// 收藏 / 隐藏分组。站点这两件事只存在浏览器本地（没有对应接口），
/// 所以这里用 UserDefaults 存同样的偏好，行为对齐网页。
enum ProviderFavorites {
    private static let favoriteKey = "aihub.providerHall.favorites"
    private static let hiddenKey = "aihub.providerHall.hidden"

    private static func load(_ key: String) -> Set<Int64> {
        let raw = UserDefaults.standard.array(forKey: key) as? [String] ?? []
        return Set(raw.compactMap { Int64($0) })
    }

    private static func save(_ values: Set<Int64>, key: String) {
        UserDefaults.standard.set(values.map { String($0) }, forKey: key)
    }

    static func favorites() -> Set<Int64> { load(favoriteKey) }
    static func hiddenGroups() -> Set<Int64> { load(hiddenKey) }

    static func isFavorite(_ id: Int64) -> Bool { favorites().contains(id) }
    static func isHidden(_ id: Int64) -> Bool { hiddenGroups().contains(id) }

    @discardableResult
    static func toggleFavorite(_ id: Int64) -> Bool {
        var values = favorites()
        let nowFavorite: Bool
        if values.contains(id) {
            values.remove(id)
            nowFavorite = false
        } else {
            values.insert(id)
            nowFavorite = true
        }
        save(values, key: favoriteKey)
        Haptics.success()
        return nowFavorite
    }

    static func setHidden(_ id: Int64, hidden: Bool) {
        var values = hiddenGroups()
        if hidden { values.insert(id) } else { values.remove(id) }
        save(values, key: hiddenKey)
        Haptics.success()
    }
}
