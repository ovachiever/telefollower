import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var deepgramKey = ""
    @State private var openAIKey = ""

    var body: some View {
        Form {
            Section("Credentials") {
                SecureField("Deepgram API key", text: $deepgramKey)
                    .onSubmit { model.setCredentialValue(deepgramKey, for: .deepgramAPIKey) }
                SecureField("OpenAI API key", text: $openAIKey)
                    .onSubmit { model.setCredentialValue(openAIKey, for: .openAIAPIKey) }
                Button("Save Credentials") {
                    model.setCredentialValue(deepgramKey, for: .deepgramAPIKey)
                    model.setCredentialValue(openAIKey, for: .openAIAPIKey)
                }
            }

            Section("Display") {
                Slider(value: $model.settings.fontSize, in: 18...72, step: 1) {
                    Text("Font Size")
                } minimumValueLabel: {
                    Text("18")
                } maximumValueLabel: {
                    Text("72")
                }
                Stepper("Read-ahead: \(model.settings.readAheadWords) words", value: $model.settings.readAheadWords, in: 4...48)
                Slider(value: $model.settings.lineHeightMultiple, in: 1.0...1.8, step: 0.05) {
                    Text("Line Height")
                }
            }

            Section("Audio") {
                Slider(value: $model.settings.vadThreshold, in: 0.0005...0.03) {
                    Text("VAD Threshold")
                }
                Stepper(
                    "Silence hangover: \(model.settings.vadHangoverMilliseconds) ms",
                    value: $model.settings.vadHangoverMilliseconds,
                    in: 100...1500,
                    step: 50
                )
            }

            Section("Models") {
                TextField("Deepgram model", text: $model.settings.deepgramModel)
                TextField("Language", text: $model.settings.language)
                TextField("Script model", text: $model.settings.openAIModel)
                TextField("Embedding model", text: $model.settings.embeddingModel)
            }

            HStack {
                Spacer()
                Button("Save Settings") {
                    model.persistSettings()
                    model.showSettings = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .onAppear {
            deepgramKey = model.credentialValue(.deepgramAPIKey)
            openAIKey = model.credentialValue(.openAIAPIKey)
        }
    }
}
