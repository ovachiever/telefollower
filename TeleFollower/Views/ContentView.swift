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

                ScriptTextView(
                    text: model.scriptText,
                    script: model.structuralScript,
                    cursor: model.cursor,
                    settings: model.settings,
                    presentationMode: model.runtime.presentationMode,
                    onWordClick: model.relocateCursor(to:)
                )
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
                model.openScriptPanel()
            } label: {
                Label("Open", systemImage: "doc.badge.plus")
            }

            Button {
                model.toggleListening()
            } label: {
                Label(model.runtime.listening ? "Stop" : "Listen", systemImage: model.runtime.listening ? "stop.fill" : "mic.fill")
            }
            .keyboardShortcut(.space, modifiers: [.command, .option])

            Toggle(isOn: Binding(
                get: { model.runtime.tangentMode },
                set: { _ in model.toggleTangentMode() }
            )) {
                Label("Tangent", systemImage: "pause.circle")
            }
            .toggleStyle(.button)

            Button {
                model.togglePresentationMode()
            } label: {
                Label("Present", systemImage: "rectangle.inset.filled")
            }

            Spacer()

            StatusPill(title: model.runtime.alignment, color: alignmentColor(model.runtime.alignment))
            StatusPill(title: model.runtime.transcription, color: model.runtime.listening ? .green : .secondary)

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

private struct Sidebar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent")
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.top, 12)

            List(model.library.recents) { recent in
                VStack(alignment: .leading, spacing: 4) {
                    Text(recent.title)
                        .font(.callout)
                        .lineLimit(1)
                    Text(recent.lastOpenedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            .listStyle(.sidebar)

            if !model.tangentCaptures.isEmpty {
                Divider()
                Text("Tangents")
                    .font(.headline)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                List(model.tangentCaptures) { tangent in
                    Text(tangent.transcript)
                        .font(.caption)
                        .lineLimit(4)
                        .padding(.vertical, 4)
                }
            }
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
