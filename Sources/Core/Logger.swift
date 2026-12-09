import Foundation

/// Simple append-only log. Errors never propagate: the tool must still work when the
/// log directory cannot be created (for example in a restricted test sandbox).
final class Logger {
    let fileURL: URL?
    private let queue = DispatchQueue(label: "com.wechatdual.logger")
    private let dateFormatter: ISO8601DateFormatter

    init(logDirectory: URL = AppPaths.logDirectory) {
        let fm = FileManager.default
        let url = logDirectory.appendingPathComponent("wechat-dual.log", isDirectory: false)
        do {
            try fm.createDirectory(at: logDirectory, withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path),
               let size = try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber,
               size.intValue > 2 * 1024 * 1024 {
                let rotated = logDirectory.appendingPathComponent("wechat-dual.log.1")
                try? fm.removeItem(at: rotated)
                try? fm.moveItem(at: url, to: rotated)
            }
            if !fm.fileExists(atPath: url.path) {
                fm.createFile(atPath: url.path, contents: nil)
            }
            self.fileURL = url
        } catch {
            self.fileURL = nil
        }
        self.dateFormatter = ISO8601DateFormatter()
        self.dateFormatter.formatOptions = [.withInternetDateTime]
    }

    func info(_ message: String) {
        write(level: "INFO", message)
    }

    func error(_ message: String) {
        write(level: "ERROR", message)
    }

    func command(_ result: CommandResult) {
        let status = result.succeeded ? "OK" : "FAILED(\(result.status))"
        let output = result.output
        if output.isEmpty {
            write(level: "CMD", "\(result.commandLine) -> \(status)")
        } else {
            write(level: "CMD", "\(result.commandLine) -> \(status)\n\(truncate(output))")
        }
    }

    func tail(maxBytes: Int = 24_000) -> String {
        guard let fileURL else { return "" }
        return queue.sync {
            guard let data = try? Data(contentsOf: fileURL) else { return "" }
            let slice = data.count > maxBytes ? data.suffix(maxBytes) : data
            return String(decoding: slice, as: UTF8.self)
        }
    }

    private func truncate(_ text: String, limit: Int = 8_000) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit)) + "\n…（输出已截断）"
    }

    private func write(level: String, _ message: String) {
        let line = "[\(dateFormatter.string(from: Date()))] [\(level)] \(message)\n"
        queue.async {
            guard let fileURL = self.fileURL,
                  let data = line.data(using: .utf8) else { return }
            do {
                let handle = try FileHandle(forWritingTo: fileURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                // Logging must never take down a build.
            }
        }
    }
}
