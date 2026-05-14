import SwiftUI

@main
struct TeleFollowerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .frame(minWidth: 980, minHeight: 680)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Script...") {
                    model.openScriptPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Save Script As...") {
                    model.saveScriptPanel()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandMenu("Session") {
                Button(model.runtime.listening ? "Stop Listening" : "Start Listening") {
                    model.toggleListening()
                }
                .keyboardShortcut(.space, modifiers: [.command, .option])

                Button(model.runtime.tangentMode ? "Resume Cursor" : "Tangent Mode") {
                    model.toggleTangentMode()
                }
                .keyboardShortcut("t", modifiers: [.command, .option])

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

        Settings {
            SettingsView(model: model)
                .frame(width: 520)
        }
    }
}
