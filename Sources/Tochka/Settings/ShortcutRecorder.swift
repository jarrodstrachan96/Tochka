import AppKit
import SwiftUI
import TochkaCore

/// Click to record a new global shortcut; Escape cancels, the trash button removes it.
struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo?
    @StateObject private var session = RecordingSession()

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if session.isRecording {
                    session.stop()
                } else {
                    session.start { combo = $0 }
                }
            } label: {
                Text(session.isRecording ? "Type shortcut…" : (combo?.display ?? "Record Shortcut"))
                    .monospaced(combo != nil && !session.isRecording)
                    .frame(minWidth: 110)
            }
            .buttonStyle(.bordered)
            .tint(session.isRecording ? .accentColor : nil)

            Button("Remove Shortcut", systemImage: "trash") {
                session.stop()
                combo = nil
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(combo == nil)
        }
        .onDisappear { session.stop() }
    }
}

@MainActor
private final class RecordingSession: ObservableObject {
    @Published private(set) var isRecording = false
    private var monitor: Any?

    func start(onRecord: @escaping (KeyCombo) -> Void) {
        guard !isRecording else { return }
        isRecording = true
        // Release our own shortcuts so pressing an existing one reaches the recorder.
        HotKeyCenter.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.keyCode == 53 { // Escape
                    self.stop()
                } else if let combo = KeyCombo(event: event) {
                    onRecord(combo)
                    self.stop()
                } else {
                    NSSound.beep()
                }
            }
            return nil
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotKeyCenter.shared.resume()
    }
}
