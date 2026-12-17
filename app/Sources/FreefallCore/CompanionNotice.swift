import Foundation

/// What the companion says when something goes wrong, in two sizes: a plain
/// line that fits the 40-character overlay label, and the full reason for the
/// answer card. Pure, so every message is testable without a window.
public struct CompanionNotice: Equatable, Sendable {
    /// The overlay label's limit, in characters.
    public static let limit = 40

    /// At most `limit` characters, plain words, never cut mid-word.
    public let short: String
    /// Everything we know, for the answer card.
    public let full: String

    public init(short: String, full: String) {
        self.short = Self.fit(short)
        self.full = full
    }

    /// `text` on one line within `limit` characters: whole words, then "…".
    public static func fit(_ text: String, limit: Int = limit) -> String {
        let one = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard one.count > limit else { return one }
        var out = ""
        for word in one.split(separator: " ") {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > limit - 1 { break }
            out = next
        }
        if out.isEmpty { out = String(one.prefix(limit - 1)) }  // one long word
        while let last = out.last, ",;:-".contains(last) { out.removeLast() }
        return out + "…"
    }

    // MARK: - Errors from the brain (`error` events)

    /// A plain line for an `error` event. Short messages pass as they are;
    /// long ones get a plain summary by code, and the card keeps the message.
    public static func error(code: String, message: String) -> CompanionNotice {
        let msg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if msg.count <= limit, !msg.isEmpty { return CompanionNotice(short: msg, full: withNextStep(msg, code: code)) }
        let lower = msg.lowercased()
        let short: String
        switch code {
        case "timeout":
            short = "等待超时，已停止"
        case "stuck":
            short = "卡在同一步，已停止"
        case "max_turns":
            short = "已达步数上限，任务尚未完成"
        case "unverified":
            short = "操作已结束，但无法确认结果"
        case "instant":
            short = "命令未执行"
        case "insert":
            short = "未能插入"
        case "agent_acting":
            short = "另一个助手正在操作"
        case "acting_lock":
            short = "无法锁定操作权限"
        case "audio", "audio_busy", "audio_empty":
            short = "没有听清"
        case "capture_start":
            short = "屏幕录制已停止"
        default:
            short = modelProblem(lower)?.short ?? "操作失败"
        }
        return CompanionNotice(short: short, full: withNextStep(msg.isEmpty ? short : msg, code: code))
    }

    /// The next step for each model failure, in the words the brain uses
    /// (providers/base.py `next_step`).
    static let keyStep = "请在“设置”>“模型”中重新输入密钥。"
    static let quotaStep = "请稍等一分钟，或选择其他模型。"
    static let slowStep = "请重试，或选择响应更快的模型。"
    static let networkStep = "请检查网络连接或代理设置，然后重试。"

    static func modelProblem(_ lower: String) -> (short: String, step: String)? {
        if lower.contains("401") || lower.contains("403") || lower.contains("api key") || lower.contains("unauthorized") {
            return ("模型拒绝了密钥", keyStep)
        } else if lower.contains("429") || lower.contains("quota") || lower.contains("rate limit") {
            return ("模型繁忙或额度已用完", quotaStep)
        } else if lower.contains("timed out") || lower.contains("took longer") || lower.contains("timeout") {
            return ("模型响应超时", slowStep)
        } else if lower.contains("connect") || lower.contains("network") || lower.contains("offline") {
            return ("无法连接模型", networkStep)
        }
        return nil
    }

    /// The card says what to do next for a model failure, unless the brain
    /// already did (it leads its message with the step).
    static func withNextStep(_ full: String, code: String) -> String {
        let named = ["timeout", "stuck", "max_turns", "unverified", "instant", "insert", "agent_acting", "acting_lock",
                     "audio", "audio_busy", "audio_empty", "capture_start"]
        guard !named.contains(code), let step = modelProblem(full.lowercased())?.step else { return full }
        let known = [keyStep, quotaStep, slowStep, networkStep, "Re-enter the key", "Wait a minute",
                     "Try again, or pick a faster model.", "Try again in a minute", "Check your connection"]
        if known.contains(where: { full.contains($0) }) { return full }
        return full + (full.hasSuffix(".") ? " " : ". ") + step
    }

    // MARK: - The connection to the brain

    /// Lost the connection; Freefall is trying again by itself.
    public static func reconnecting(reason: String, attempt: Int, of total: Int) -> CompanionNotice {
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompanionNotice(
            short: "与大脑进程断开，正在重连",
            full: "Freefall 与大脑进程的连接已断开" + (why.isEmpty ? "" : "（\(why)）")
                + "。正在自动重连（第 \(attempt) 次，共 \(total) 次）。恢复连接前不会执行操作。")
    }

    /// Back after a lost connection.
    public static let reconnected = CompanionNotice(
        short: "已恢复连接",
        full: "Freefall 已重新连接大脑进程。断开连接时运行的任务已停止，请重新发出请求。")

    /// Every try failed: the user decides what next.
    public static func gaveUp(reason: String, tries: Int) -> CompanionNotice {
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompanionNotice(
            short: "无法连接大脑进程",
            full: "Freefall 尝试 \(tries) 次后仍无法连接大脑进程" + (why.isEmpty ? "" : "（\(why)）")
                + "。请在“设置”>“模型”中检查大脑地址，或重新发出请求再试一次。")
    }

    // MARK: - Live

    /// Live was refused because the voice stays on this Mac. Names what keeps
    /// Live off: the speech `model` picked, the "Voice stays on this Mac"
    /// switch (`whisperServer`), or, with neither set in the app, the
    /// connected brain's own choice. Both settings are named when both are
    /// on: changing only one would leave Live refused. What to do comes
    /// first, because the bubble cuts long text. For a setting it never says
    /// the voice stays here: a brain someone else started can ignore it.
    public static func liveRefused(model: LocalSpeechModel?, whisperServer: Bool) -> CompanionNotice {
        let why = "实时模式会将你的语音实时发送给模型。"
        if let model {
            return CompanionNotice(
                short: "\(model.name) 已选用，实时模式已关闭",
                full: (whisperServer
                    ? "如需使用实时模式，请在“设置”>“语音”>“语音识别”中选择“云端”，并关闭“在本机处理语音”。"
                    : "如需使用实时模式，请在“设置”>“语音”>“语音识别”中将 \(model.name) 改为“云端”。") + why)
        }
        if whisperServer {
            return CompanionNotice(
                short: "已启用本机语音处理，实时模式已关闭",
                full: "如需使用实时模式，请在“设置”>“语音”中关闭“在本机处理语音”。" + why)
        }
        return CompanionNotice(
            short: "大脑进程在本机处理语音，实时模式已关闭",
            full: "如需使用实时模式，请用 --stt 指定云端语音服务来启动大脑进程，或在 ~/.config/freefall/config.toml 中设置 stt。"
                + "如果刚更改了“设置”>“语音”，请稍后重试。")
    }
}

/// When to try the brain again after the connection drops: a few quick tries
/// that back off, then stop and say so. Pure, so the schedule is testable.
public struct ReconnectPolicy: Equatable, Sendable {
    public let delays: [Double]

    public init(delays: [Double] = [0.5, 1, 2, 4, 8]) { self.delays = delays }

    public var tries: Int { delays.count }

    /// Seconds before try `attempt` (1-based), or nil when every try is used.
    public func delay(before attempt: Int) -> Double? {
        attempt >= 1 && attempt <= delays.count ? delays[attempt - 1] : nil
    }
}
