import Foundation
import FreefallClient
import FreefallCore

/// "Copy a report" (Settings > About, and the card that shows a problem).
/// What goes in, and what never does, is `DiagnosticReport`'s job; this
/// gathers the app's side of it.
extension AppState {
    /// The last 64 KB of each brain log, current first. Missing files are skipped.
    func brainLogsForReport(maxBytes: Int = 64 * 1024) -> [(name: String, text: String)] {
        let urls = [brain.logURL] + BrainLogs.previous(brain.logURL)
        return urls.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return (url.lastPathComponent, String(decoding: data.suffix(maxBytes), as: UTF8.self))
        }
    }

    func reportFacts(now: Date = Date()) -> DiagnosticReport.Facts {
        let account = BrainLaunch.provider(named: provider).keyAccount
        let key = account.map { keyIsSaved($0) ? "saved" : "missing" } ?? "not-needed"
        let brainState: String = switch status {
        case .off: "已关闭"
        case .connecting: "正在连接"
        case .connected: "已连接"
        case .unreachable(let why): "无法连接（\(why)）"
        }
        let last = tasks.first.map { task in
            let state = switch task.state {
            case "queued": "排队中"
            case "active": "进行中"
            case "done": "已完成"
            case "stopped": "已停止"
            default: task.state
            }
            return DiagnosticReport.LastTask(state: state, mode: InputMode(rawValue: task.mode)?.title ?? task.mode,
                                             steps: task.steps.count, seconds: task.duration)
        }
        return DiagnosticReport.Facts(
            appVersion: Freefall.version, macOS: ProcessInfo.processInfo.operatingSystemVersionString,
            macModel: Self.macModel(), mode: mode.title, captureMode: captureMode == .screen ? "整个屏幕" : "单个 App",
            provider: provider, model: model, modelKey: key, brain: "\(brainState)（\(brainURL)）",
            permissions: currentPermissions(now: now), lastTask: last,
            lastProblem: answerIsProblem ? answer : nil)
    }

    /// The report text. Saved keys are read only to remove them from it:
    /// every saved key, not only the current brain's, since brain.1-3.log may
    /// come from a brain that used another provider.
    func diagnosticReport() -> String {
        let secrets = Array(brainKeys(BrainLaunch.everyKeyAccount(stored: savedKeyAccounts())).values)
        return DiagnosticReport.text(reportFacts(), logs: brainLogsForReport(), secrets: secrets)
    }

    func copyReport() {
        answerNote = pasteboard.write(diagnosticReport()) ? "已复制报告" : "无法复制"
    }

    static func macModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "未知" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "未知" }
        return String(cString: bytes)
    }
}
