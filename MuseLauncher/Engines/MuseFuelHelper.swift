import Foundation

/// Plugin live-fuel JS bridge & host shim generator matching upstream `MuseFuelHelper.java`.
public enum MuseFuelHelper {
    public static let fuelScriptVersion = "1.2-fuel"
    public static let hostShimVersion = "1.1-host"

    public static func buildFuelBridgeScript() -> String {
        ScriptResources.load("muse_fuel_bridge") ?? ""
    }

    public static func buildFuelStopScript() -> String {
        "(function(){try{if(window.__museFuelBridge&&window.__museFuelBridge.stop){window.__museFuelBridge.stop();}}catch(e){}})();"
    }

    public static func buildFuelSendCall(requestId: String, promptText: String, stopMarker: String = "") -> String {
        let jsReq = ScriptResources.jsonQuote(requestId)
        let jsPrompt = ScriptResources.jsonQuote(promptText)
        let jsStop = ScriptResources.jsonQuote(stopMarker)
        return "(function(){try{if(window.__museFuelBridge&&window.__museFuelBridge.sendPrompt){window.__museFuelBridge.sendPrompt(\(jsReq),\(jsPrompt),\(jsStop));}}catch(e){}})();"
    }

    public static func buildFuelNewChatCall() -> String {
        "(function(){try{if(window.__museFuelBridge&&window.__museFuelBridge.startNewChat){window.__museFuelBridge.startNewChat();}}catch(e){}})();"
    }

    public static func buildPluginHostShimScript(initialContextJSON: String) -> String {
        let safeCtx = initialContextJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{}" : initialContextJSON
        let template = ScriptResources.load("plugin_host_shim") ?? ""
        return template.replacingOccurrences(of: "__safeCtx__", with: safeCtx)
    }

    public static func buildDispatchToPluginScript(eventJSON: String) -> String {
        let safe = eventJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{}" : eventJSON
        return "(function(){try{if(window.MusePluginHost&&typeof window.MusePluginHost._onNativeEvent==='function'){window.MusePluginHost._onNativeEvent(\(safe));}}catch(e){}})();"
    }

    public static func stripStateMarker(_ reply: String) -> String {
        guard let range = reply.range(of: "<<<STATE>>>") else { return reply }
        return String(reply[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
