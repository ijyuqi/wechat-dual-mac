import Foundation

struct CommandResult {
    let executable: String
    let arguments: [String]
    let status: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { status == 0 }

    var output: String {
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty { return err }
        if err.isEmpty { return out }
        return out + "\n" + err
    }

    var commandLine: String {
        ([executable] + arguments).joined(separator: " ")
    }
}

enum ShellError: LocalizedError {
    case launchFailed(command: String, reason: String)
    case failed(CommandResult)

    var errorDescription: String? {
        switch self {
        case let .launchFailed(command, reason):
            return "无法执行命令：\(command)\n\(reason)"
        case let .failed(result):
            return "命令失败（退出码 \(result.status)）：\(result.commandLine)\n\(result.output)"
        }
    }
}

/// Runs a process without a shell and captures stdout/stderr. Output is written to
/// temporary files instead of pipes so large `codesign`/`ditto` output cannot deadlock.
enum Shell {
    @discardableResult
    static func run(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("wechat-dual-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let outURL = tempDir.appendingPathComponent("stdout")
        let errURL = tempDir.appendingPathComponent("stderr")
        guard fm.createFile(atPath: outURL.path, contents: nil),
              fm.createFile(atPath: errURL.path, contents: nil) else {
            throw ShellError.launchFailed(command: executable, reason: "无法创建临时输出文件")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outHandle = try FileHandle(forWritingTo: outURL)
        let errHandle = try FileHandle(forWritingTo: errURL)

        defer {
            outHandle.closeFile()
            errHandle.closeFile()
        }

        process.standardOutput = outHandle
        process.standardError = errHandle

        do {
            try process.run()
        } catch {
            throw ShellError.launchFailed(command: executable, reason: error.localizedDescription)
        }

        process.waitUntilExit()

        let outData = (try? Data(contentsOf: outURL)) ?? Data()
        let errData = (try? Data(contentsOf: errURL)) ?? Data()

        return CommandResult(
            executable: executable,
            arguments: arguments,
            status: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }

    @discardableResult
    static func runChecked(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        let result = try run(executable, arguments)
        guard result.succeeded else { throw ShellError.failed(result) }
        return result
    }
}
