import SwiftUI

@MainActor
enum TeleFollowerAppState {
    static let model = AppModel()
}

@MainActor
final class MainWindowPresenter {
    static let shared = MainWindowPresenter()

    private var mainWindow: NSWindow?

    func ensureMainWindow() {
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        NSApp.setActivationPolicy(.regular)
        let contentView = ContentView(model: TeleFollowerAppState.model)
            .frame(minWidth: 980, minHeight: 680)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "TeleFollower"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: contentView)
        window.setFrame(NSRect(x: 180, y: 120, width: 1100, height: 760), display: true)
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        mainWindow = window
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        super.init()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, shouldRestoreApplicationState coder: NSCoder) -> Bool {
        false
    }

    func application(_ application: NSApplication, shouldSaveApplicationState coder: NSCoder) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            MainWindowPresenter.shared.ensureMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainWindowPresenter.shared.ensureMainWindow()
        }
        return true
    }
}

@main
struct TeleFollowerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = TeleFollowerAppState.model

    init() {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        for delay in [0.25, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                MainWindowPresenter.shared.ensureMainWindow()
            }
        }
    }

    var body: some Scene {
        Settings {
            SettingsView(model: model)
                .frame(width: 520)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Script") {
                    MainWindowPresenter.shared.ensureMainWindow()
                    model.newScript()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("Open Script...") {
                    MainWindowPresenter.shared.ensureMainWindow()
                    model.openScriptPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Paste Script") {
                    MainWindowPresenter.shared.ensureMainWindow()
                    Task { await model.pasteScriptFromClipboard() }
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Button(model.isEditingScript ? "Use Script" : "Edit Script") {
                    if model.isEditingScript {
                        Task { await model.commitDraftScript() }
                    } else {
                        model.editCurrentScript()
                    }
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(model.isEditingScript && !model.canProcessDraft)

                Button("Save Script As...") {
                    model.saveScriptPanel()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandMenu("Session") {
                Button(model.runtime.listening ? "Stop" : "Start") {
                    model.toggleListening()
                }
                .keyboardShortcut(.space, modifiers: [.command, .option])
                .disabled(!model.runtime.listening && !model.canStartMic)

                Button(model.runtime.presentationMode ? "Exit Presentation" : "Presentation Mode") {
                    model.togglePresentationMode()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
            }

            CommandGroup(after: .appSettings) {
                Button("TeleFollower Settings...") {
                    model.showSettings = true
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
        }
    }
}
