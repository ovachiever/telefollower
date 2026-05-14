import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if !model.runtime.presentationMode {
                TopBar(model: model)
                Divider()
            }

            HStack(spacing: 0) {
                if !model.runtime.presentationMode {
                    Sidebar(model: model)
                    Divider()
                }

                if model.isEditingScript || model.structuralScript == nil {
                    ScriptEditorView(model: model)
                } else {
                    ScriptTextView(
                        text: model.scriptText,
                        script: model.structuralScript,
                        cursor: model.cursor,
                        settings: model.settings,
                        presentationMode: model.runtime.presentationMode,
                        onWordClick: model.relocateCursor(to:)
                    )
                }
            }

            if !model.runtime.presentationMode {
                Divider()
                BottomStatus(model: model)
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct TopBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.newScript()
            } label: {
                Label("New", systemImage: "doc")
            }

            Button {
                model.openScriptPanel()
            } label: {
                Label("Open", systemImage: "doc.badge.plus")
            }

            Button {
                Task { await model.pasteScriptFromClipboard() }
            } label: {
                Label("Paste", systemImage: "doc.on.clipboard")
            }

            if model.isEditingScript {
                Button {
                    Task { await model.commitDraftScript() }
                } label: {
                    Label(model.isProcessingScript ? "Preparing" : "Use Script", systemImage: "checkmark.circle")
                }
                .disabled(!model.canProcessDraft)
            } else {
                Button {
                    model.editCurrentScript()
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
            }

            Button {
                model.toggleListening()
            } label: {
                Label(model.micButtonTitle, systemImage: model.runtime.listening ? "stop.fill" : "mic.fill")
            }
            .keyboardShortcut(.space, modifiers: [.command, .option])
            .disabled(!model.runtime.listening && !model.canStartMic)

            Button {
                model.togglePresentationMode()
            } label: {
                Label("Present", systemImage: "rectangle.inset.filled")
            }

            Spacer()

            StatusPill(title: model.runtime.alignment, color: alignmentColor(model.runtime.alignment))
            StatusPill(title: model.runtime.transcription, color: micColor(model.runtime.listenState))

            Button {
                model.showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .help("Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func micColor(_ state: ListenState) -> Color {
        switch state {
        case .idle:
            return .secondary
        case .starting, .connecting:
            return .orange
        case .ready:
            return .blue
        case .streamingAudio, .hearingSpeech:
            return .green
        case .error:
            return .red
        }
    }

    private func alignmentColor(_ mode: String) -> Color {
        switch mode {
        case AlignmentMode.tracking.rawValue:
            return .green
        case AlignmentMode.groupInterior.rawValue:
            return .blue
        case AlignmentMode.parked.rawValue:
            return .orange
        case AlignmentMode.searching.rawValue, AlignmentMode.jumping.rawValue:
            return .purple
        case AlignmentMode.recovering.rawValue:
            return .teal
        default:
            return .secondary
        }
    }
}

private struct ScriptEditorView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Script")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await model.pasteScriptFromClipboard() }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                Button {
                    Task { await model.commitDraftScript() }
                } label: {
                    Label(model.isProcessingScript ? "Preparing" : "Use Script", systemImage: "checkmark.circle")
                }
                .disabled(!model.canProcessDraft)
            }

            TextEditor(text: $model.draftScriptText)
                .font(.system(size: 18, weight: .regular, design: .default))
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: model.draftScriptText) {
                    model.draftScriptDidChange()
                }
                .overlay(alignment: .topLeading) {
                    if model.draftScriptText.isEmpty {
                        Text("Script text")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 18))
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(14)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct Sidebar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent")
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.top, 12)

            List(model.library.recents) { recent in
                Button {
                    model.openRecent(recent)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recent.title)
                            .font(.callout)
                            .lineLimit(1)
                        Text(recent.lastOpenedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)
            }
            .listStyle(.sidebar)
        }
        .frame(width: 230)
    }
}

private struct BottomStatus: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.runtime.preprocessing)
                Spacer()
                if let decision = model.lastDecision {
                    Text(decision.reason)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(.caption)

            if let degraded = model.runtime.degradedReason {
                Text(degraded)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }

            if let error = model.runtime.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            if let last = model.transcriptLines.last {
                Text(last)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
    }
}

private struct StatusPill: View {
    var title: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.caption)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
