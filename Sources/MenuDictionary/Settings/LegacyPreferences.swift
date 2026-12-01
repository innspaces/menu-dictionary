import CryptoKit
import Foundation

/// 更换应用标识后迁移轻词自己的偏好。用旧域名的摘要做精确匹配，避免在新包内嵌入原标识。
enum LegacyPreferences {
    private static let domainDigest = "bfc893628d264cd3b8daa0e2f92caecf74e531c41e5ab4f110382958d731e6d2"
    private static let completedKey = "didMigrateLegacyPreferences"
    private static let keys = ["lookupAppearance", "lastPanelQuery", "NSWindow Frame LookupDetail",
                               "SUEnableAutomaticChecks", "SUAutomaticallyUpdate"]

    static func migrateIfNeeded(to defaults: UserDefaults = .standard, in directory: URL = URL.libraryDirectory.appending(path: "Preferences")) {
        guard !defaults.bool(forKey: completedKey),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        if let name = names.first(where: isLegacyPreferencesFile) {
            let domain = (name as NSString).deletingPathExtension
            guard let saved = defaults.persistentDomain(forName: domain) else { return }
            // 中途退出后可再次迁移，新标识下已经更改过的设置优先。
            for key in keys where defaults.object(forKey: key) == nil {
                if let value = saved[key] { defaults.set(value, forKey: key) }
            }
        }
        defaults.set(true, forKey: completedKey)
    }

    private static func isLegacyPreferencesFile(_ name: String) -> Bool {
        guard name.hasPrefix("local."), name.hasSuffix(".menu-dictionary.plist") else { return false }
        let domain = (name as NSString).deletingPathExtension
        let digest = SHA256.hash(data: Data(domain.utf8)).map { String(format: "%02x", $0) }.joined()
        return digest == domainDigest
    }
}
