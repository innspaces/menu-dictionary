import Foundation

/// 只在本机保存最近成功查到的五个词条，最近查询的放在最前面。
@MainActor
struct LookupHistory {
    private let defaults: UserDefaults
    private let key = "recentLookupWords"
    private let limit = 5

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var words: [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    func record(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isNewline), LookupIntent(trimmed) != .passage else { return }
        let others = words.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        defaults.set([trimmed] + others.prefix(limit - 1), forKey: key)
    }
}
