import Foundation

/// 4-level Auto-Approve Assistant matching upstream `AutoApproveHelper.java` (v2.5-launcher).
public enum AutoApproveHelper {
    public static let scriptVersion = "2.5-launcher"

    public static let levelOff = 0
    public static let levelForeground = 1
    public static let levelMultiAccount = 2
    public static let levelFullBackground = 3

    public static func clampLevel(_ level: Int) -> Int {
        min(max(level, levelOff), levelFullBackground)
    }

    public static func levelShortName(_ level: Int, chinese: Bool = true) -> String {
        switch clampLevel(level) {
        case levelForeground: return chinese ? "仅当前页" : "Current Tab"
        case levelMultiAccount: return chinese ? "多账号同步" : "Multi-Account"
        case levelFullBackground: return chinese ? "全后台保活" : "Full Background"
        default: return chinese ? "关闭" : "Off"
        }
    }

    public static func buildSyncScript(level: Int) -> String {
        let clamped = clampLevel(level)
        if clamped <= levelOff { return buildStopScript() }
        return buildStartScript(allowBackground: clamped >= levelMultiAccount)
    }

    public static func buildStopScript() -> String {
        "(function(){try{if(window.__museAutoApprove&&typeof window.__museAutoApprove.stop==='function'){window.__museAutoApprove.stop();}}catch(e){}})();"
    }

    public static func buildStartScript(allowBackground: Bool) -> String {
        let core = ScriptResources.load("auto_approve_core") ?? ""
        return "\(core)\nwindow.__museAutoApprove&&window.__museAutoApprove.start(\(allowBackground ? "true" : "false"));"
    }
}
