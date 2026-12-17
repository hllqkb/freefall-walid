import Foundation

/// The macOS permission that lets Freefall press and type in other apps.
/// macOS 27.3 moved it from Accessibility to "System & App Protection
/// Override" (support.apple.com/149699), and the Accessibility link opens
/// that page. Freefall names the page the user lands on, and says that it can
/// be limited to chosen apps (public #1508).
public enum ControlPermission {
    public static let overrideName = "系统与 App 保护覆盖"

    static func movesToOverride(_ v: OperatingSystemVersion) -> Bool {
        v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3)
    }

    /// The name System Settings shows for it on macOS `v`.
    public static func name(_ v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> String {
        movesToOverride(v) ? overrideName : "辅助功能"
    }

    /// One line under the permission row, nil where the old name still holds.
    public static func note(_ v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> String? {
        guard movesToOverride(v) else { return nil }
        return "在此版本的 macOS 中，Freefall 等 App 的辅助功能权限位于“\(overrideName)”。"
            + "你可以只选择允许 Freefall 控制的 App，并设为“先询问”或“随时允许”，"
            + "无需选择“绕过系统保护”。"
    }
}
