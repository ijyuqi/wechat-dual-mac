import Foundation

struct AppState: Codable {
    var schema: Int
    var sourcePath: String
    var sourceBuild: String
    var sourceVersion: String
    var clonePath: String
    var cloneBundleID: String
    var createdAt: Date
    var builtAt: Date
    var appVersion: String

    static func make(source: WeChatSource, clonePath: URL, bundleID: String) -> AppState {
        AppState(
            schema: AppPaths.stateSchema,
            sourcePath: source.appURL.path,
            sourceBuild: source.build,
            sourceVersion: source.shortVersion,
            clonePath: clonePath.path,
            cloneBundleID: bundleID,
            createdAt: Date(),
            builtAt: Date(),
            appVersion: AppPaths.appVersion
        )
    }
}

final class StateStore {
    let url: URL

    init(url: URL = AppPaths.stateFile) {
        self.url = url
    }

    func load() -> AppState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var state = try? decoder.decode(AppState.self, from: data) else { return nil }
        if state.cloneBundleID.isEmpty {
            state.cloneBundleID = AppPaths.cloneBundleID
        }
        return state
    }

    func save(_ state: AppState) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: url, options: .atomic)
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
