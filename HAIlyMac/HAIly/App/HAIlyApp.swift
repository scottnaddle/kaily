import AppKit
import SwiftUI

@main
@MainActor
struct HAIlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView()
                .environmentObject(appDelegate.orchestrator)
        } label: {
            MenuBarStatusLabel(orchestrator: appDelegate.orchestrator)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
struct MenuBarStatusLabel: View {
    @ObservedObject var orchestrator: AssistOrchestrator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: symbolName)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 15, weight: .medium))
            .opacity(orchestrator.menuBarOpacity)
            .symbolEffect(
                .pulse,
                isActive: orchestrator.menuBarStatus == .busy && !reduceMotion
            )
            .accessibilityLabel(orchestrator.menuBarAccessibilityLabel)
            .help(orchestrator.menuBarAccessibilityLabel)
    }

    private var symbolName: String {
        switch orchestrator.menuBarStatus {
        case .needsPermission:
            return "exclamationmark.triangle"
        case .busy:
            return reduceMotion ? "ellipsis" : "sparkles"
        case .active, .paused:
            return "sparkles"
        }
    }
}
