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
        if msg.count <= limit, !msg.isEmpty { return CompanionNotice(short: msg, full: msg) }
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
            if lower.contains("401") || lower.contains("403") || lower.contains("api key") || lower.contains("unauthorized") {
                short = "模型拒绝了密钥"
            } else if lower.contains("429") || lower.contains("quota") || lower.contains("rate limit") {
                short = "模型繁忙或额度已用完"
            } else if lower.contains("timed out") || lower.contains("took longer") || lower.contains("timeout") {
                short = "模型响应超时"
            } else if lower.contains("connect") || lower.contains("network") || lower.contains("offline") {
                short = "无法连接模型"
            } else {
                short = "操作失败"
            }
        }
        return CompanionNotice(short: short, full: msg.isEmpty ? short : msg)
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
