import SwiftUI

@main
struct MuseLauncherApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainContainerView()
                .environmentObject(appState)
                .onOpenURL { url in
                    appState.handleDeepLink(url)
                }
                .onReceive(NotificationCenter.default.publisher(for: .openMuseAccountShortcut)) { note in
                    if let accId = note.userInfo?["accountId"] as? Int64 {
                        if (note.userInfo?["fullscreen"] as? Bool) == true {
                            appState.isFullscreen = true
                            appState.store.isFullscreen = true
                        }
                        appState.switchAccount(id: accId)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    appState.webViewPool.handleMemoryWarning()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                appState.noteDidEnterBackground()
                appState.lockAppIfEnabled()
                if appState.downloadManager.bannerDownload != nil {
                    BackgroundKeepAliveManager.shared.beginShortBackgroundTask(name: "MuseDownload")
                }
                appState.webViewPool.scheduleBackgroundEviction()
                appState.updateBackgroundKeepAliveState()
            case .active:
                BackgroundKeepAliveManager.shared.endShortBackgroundTask()
                appState.webViewPool.cancelBackgroundEviction()
                appState.handleReturnToForeground()
                if !appState.isBlankStartScreen && !appState.isAppLocked {
                    appState.webViewPool.checkLoginStatus(accountId: appState.currentAccountId)
                }
            default:
                break
            }
        }
    }
}
