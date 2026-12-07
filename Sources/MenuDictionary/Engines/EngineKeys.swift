import CryptoKit
import Foundation

/// 每个引擎独立保存。目录仅当前账户可进入，密钥不进入偏好、应用包或更新包。
struct EngineKeys: Sendable {
    static let local = EngineKeys(directory: URL.applicationSupportDirectory
        .appending(path: "com.qingci/EngineKeys", directoryHint: .isDirectory))
    let directory: URL

    private struct Credential: Codable {
        let base: String
        let key: String
    }

    private func file(_ id: String) -> URL {
        let name = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name)
    }

    /// 缺少文件表示需要重新填写。空密钥则表示用户明确保存了免鉴权服务。
    func read(_ engine: Engine) throws -> String? {
        do {
            let data = try Data(contentsOf: file(engine.id))
            let credential = try JSONDecoder().decode(Credential.self, from: data)
            guard credential.base == engine.base else { return nil }
            return credential.key
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw EngineError("无法读取本机密钥，请检查轻词数据目录")
        }
    }

    func write(_ key: String, for engine: Engine) throws {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let target = file(engine.id)
            let data = try JSONEncoder().encode(Credential(base: engine.base, key: key))
            try data.write(to: target, options: .atomic)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        } catch {
            throw EngineError("无法保存本机密钥，请检查轻词数据目录权限")
        }
    }

    func remove(_ id: String) throws {
        do { try FileManager.default.removeItem(at: file(id)) }
        catch CocoaError.fileNoSuchFile { return }
        catch { throw EngineError("无法移除本机密钥") }
    }
}
