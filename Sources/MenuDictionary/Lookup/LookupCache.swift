import Foundation

/// 仅保留本次运行中最近使用的完整结果。条目很少，按访问顺序排列即可。
@MainActor
final class LookupCache {
    struct Key: Equatable {
        let text: String
        let scope: LookupScope
        let engine: Engine?
        let source: PassageLanguage?
        let target: PassageLanguage?
    }

    struct Value {
        let result: LookupResult
        let detectedSource: String?
    }

    private struct Entry {
        let key: Key
        let value: Value
        let cost: Int
    }

    private let countLimit: Int
    private let byteLimit: Int
    private var entries: [Entry] = []

    init(countLimit: Int = 20, byteLimit: Int = 2 * 1024 * 1024) {
        self.countLimit = countLimit
        self.byteLimit = byteLimit
    }

    func value(for key: Key) -> Value? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let hit = entries.remove(at: index)
        entries.append(hit)
        return hit.value
    }

    /// 构造对照选项时不改变最近使用次序。
    func peek(_ key: Key) -> Value? {
        entries.first { $0.key == key }?.value
    }

    func store(_ value: Value, for key: Key) {
        entries.removeAll { $0.key == key }
        var cost = key.text.utf8.count + value.result.estimatedBytes
        if let engine = key.engine {
            cost += engine.wordPrompt.utf8.count + engine.passagePrompt.utf8.count
            cost += engine.base.utf8.count + engine.model.utf8.count + engine.name.utf8.count
        }
        guard cost <= byteLimit else { return }
        entries.append(Entry(key: key, value: value, cost: cost))
        var total = entries.reduce(0) { $0 + $1.cost }
        while entries.count > countLimit || total > byteLimit {
            total -= entries.removeFirst().cost
        }
    }

    func remove(engineID: String) {
        entries.removeAll { $0.key.engine?.id == engineID }
    }
}

private extension LookupResult {
    /// 按文本和逐句对照结构估算占用，过大的结果仅供当前窗口阅读。
    var estimatedBytes: Int {
        switch self {
        case .translation(let text):
            let sentences = text.alignment.source.count + text.alignment.target.count
            return 512 + 3 * (text.source.utf8.count + text.translation.utf8.count)
                + sentences * 96 + text.sentencePairs.count * 80
        case .definition(let word):
            var bytes = 512 + word.word.utf8.count + (word.pinyin?.utf8.count ?? 0)
            for sound in word.pronunciations {
                bytes += 64 + (sound.phonetic?.utf8.count ?? 0) + (sound.audioURL?.absoluteString.utf8.count ?? 0)
            }
            for sense in word.senses {
                bytes += 96 + sense.translation.utf8.count + (sense.gloss?.utf8.count ?? 0)
                bytes += (sense.partOfSpeech?.utf8.count ?? 0) + (sense.audioURL?.absoluteString.utf8.count ?? 0)
            }
            for example in word.examples {
                bytes += 96 + example.sentence.utf8.count + (example.translation?.utf8.count ?? 0)
                bytes += (example.sourceTerm?.utf8.count ?? 0) + (example.translatedTerm?.utf8.count ?? 0)
            }
            for item in word.phrases + word.webTranslations { bytes += 24 + item.utf8.count }
            return bytes
        }
    }
}
