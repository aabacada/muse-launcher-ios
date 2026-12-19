import Foundation

/// Theme cookie and DOM sync helper matching upstream `ThemeCookieHelper.java`.
public enum ThemeCookieHelper {
    public static let themeCookieName = "theme"

    public static func buildThemeCookieHeader(existingCookies: String?, dark: Bool) -> String {
        let mode = dark ? "dark" : "light"
        var obj = parseExistingThemeJson(existingCookies)
        obj["mode"] = mode
        let rawJson = (try? JSONSerialization.data(withJSONObject: obj, options: []))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{\"mode\":\"\(mode)\"}"
        let encoded = rawJson.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? rawJson
        return "\(themeCookieName)=\(encoded); Domain=.muse.ai; Path=/; Max-Age=31536000; SameSite=Lax; Secure"
    }

    public static func buildClearHostThemeCookieHeader() -> String {
        "\(themeCookieName)=; Path=/; Max-Age=0; SameSite=Lax; Secure"
    }

    public static func buildDomThemeSyncScript(dark: Bool) -> String {
        let mode = dark ? "dark" : "light"
        return """
        (function(mode){try{
          var r=document.documentElement;
          if(r){r.classList.remove('light','dark');r.classList.add(mode);r.style.colorScheme=mode;}
          var host=(location.hostname||'').toLowerCase();
          if(host==='muse.ai'||host.endsWith('.muse.ai')){
            var obj={};
            var parts=(document.cookie||'').split(';');
            for(var i=0;i<parts.length;i++){
              var p=parts[i].trim();
              if(p.indexOf('theme=')===0){
                try{
                  var raw=decodeURIComponent(p.substring(6));
                  if(raw&&raw.charAt(0)==='{'){
                    var parsed=JSON.parse(raw);
                    if(parsed&&typeof parsed==='object'&&!Array.isArray(parsed)){
                      var ks=Object.keys(parsed);
                      for(var k=0;k<ks.length;k++)obj[ks[k]]=parsed[ks[k]];
                    }
                  }
                }catch(e){}
              }
            }
            obj.mode=mode;
            document.cookie='theme=; Path=/; Max-Age=0; SameSite=Lax; Secure';
            document.cookie='theme='+encodeURIComponent(JSON.stringify(obj))+'; Domain=.muse.ai; Path=/; Max-Age=31536000; SameSite=Lax; Secure';
          }
        }catch(e){}})('\(mode)');
        """
    }

    static func parseExistingThemeJson(_ existingCookies: String?) -> [String: Any] {
        var merged: [String: Any] = [:]
        guard let existingCookies, !existingCookies.isEmpty else { return merged }
        let prefix = "\(themeCookieName)="
        for part in existingCookies.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(prefix) else { continue }
            let rawValue = String(trimmed.dropFirst(prefix.count))
            if let parsed = parseJsonObject(rawValue) {
                for (k, v) in parsed { merged[k] = v }
            }
        }
        return merged
    }

    private static func parseJsonObject(_ rawValue: String) -> [String: Any]? {
        guard !rawValue.isEmpty else { return nil }
        if let decoded = rawValue.removingPercentEncoding,
           decoded.hasPrefix("{"),
           let data = decoded.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return obj
        }
        if rawValue.hasPrefix("{"),
           let data = rawValue.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return obj
        }
        return nil
    }
}
