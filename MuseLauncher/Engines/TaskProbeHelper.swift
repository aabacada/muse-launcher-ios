import Foundation

/// DOM task probe script generator matching upstream `TaskProbeHelper.java` (v1.2-launcher).
public enum TaskProbeHelper {
    public static let scriptVersion = "1.2-launcher"

    public static func buildSyncScript(enabled: Bool) -> String {
        enabled ? buildStartScript() : buildStopScript()
    }

    public static func buildStartScript() -> String {
        let core = ScriptResources.load("task_probe_core") ?? ""
        return "\(core)\n;(function(){try{if(window.__museTaskProbe)window.__museTaskProbe.start();}catch(e){}})();"
    }

    public static func buildStopScript() -> String {
        ";(function(){try{if(window.__museTaskProbe)window.__museTaskProbe.stop();}catch(e){}})();"
    }
}
