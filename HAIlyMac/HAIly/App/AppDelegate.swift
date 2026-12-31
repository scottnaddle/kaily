import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let orchestrator = AssistOrchestrator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = NSApp.setActivationPolicy(.accessory)
        orchestrator.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        orchestrator.recheckPermissions(showSpinner: false)
        orchestrator.refreshKeyStatus()
        orchestrator.refreshUndoAvailability()
    }

    func applicationWillTerminate(_ notification: Notification) {
        orchestrator.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
