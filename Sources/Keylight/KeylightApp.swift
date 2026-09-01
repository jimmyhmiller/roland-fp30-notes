import SwiftUI
import CoreMIDI
import CoreAudioKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

private extension Color {
    static var keylightWindowBackground: Color {
#if os(macOS)
        Color(nsColor: .windowBackgroundColor)
#else
        Color(uiColor: .systemBackground)
#endif
    }
}

private let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

private func noteName(_ note: UInt8) -> String {
    "\(noteNames[Int(note) % 12])\(Int(note) / 12 - 1)"
}

struct PlayedNote: Identifiable, Equatable {
    let midi: UInt8
    let velocity: UInt8
    var id: UInt8 { midi }
}

struct ScoreMoment: Identifiable, Equatable {
    let id: UUID
    var notes: [PlayedNote]
}

final class ScoreRecorder: ObservableObject {
    @Published private(set) var moments: [ScoreMoment] = []
    @Published private(set) var isRecording = false
    private var chordStartedAt: Date?
    private let chordWindow: TimeInterval = 0.14

    func start() {
        moments = []
        chordStartedAt = nil
        isRecording = true
    }

    func stop() {
        isRecording = false
    }

    func capture(status: UInt8, note: UInt8, velocity: UInt8) {
        guard isRecording, (status & 0xF0) == 0x90, velocity > 0 else { return }
        let now = Date()
        let played = PlayedNote(midi: note, velocity: velocity)
        if let chordStartedAt, now.timeIntervalSince(chordStartedAt) <= chordWindow, !moments.isEmpty {
            let lastIndex = moments.index(before: moments.endIndex)
            if !moments[lastIndex].notes.contains(where: { $0.midi == note }) {
                moments[lastIndex].notes.append(played)
                moments[lastIndex].notes.sort { $0.midi < $1.midi }
            }
        } else {
            moments.append(ScoreMoment(id: UUID(), notes: [played]))
            chordStartedAt = now
        }
    }

    func clear() { moments = []; chordStartedAt = nil }
}

private struct GrandStaffView: View {
    let notes: [PlayedNote]
    let moments: [ScoreMoment]

    init(notes: [PlayedNote]) { self.notes = notes; self.moments = [] }
    init(moments: [ScoreMoment]) { self.notes = []; self.moments = moments }

    private let sharpPitchClasses: Set<Int> = [1, 3, 6, 8, 10]
    private let letterDegree = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]

    var body: some View {
        Canvas { context, size in
            let lineGap: CGFloat = 13
            let left: CGFloat = 82
            let right = size.width - 28
            let trebleBottom: CGFloat = 104
            let bassBottom: CGFloat = 244

            drawStaff(context: &context, left: left, right: right, bottom: trebleBottom, gap: lineGap)
            drawStaff(context: &context, left: left, right: right, bottom: bassBottom, gap: lineGap)
            drawBrace(context: &context, x: left - 18, top: trebleBottom - lineGap * 4, bottom: bassBottom)

            drawText("RIGHT HAND", at: CGPoint(x: 16, y: 24), context: &context, font: .caption2.weight(.bold), color: .secondary)
            drawText("𝄞", at: CGPoint(x: left + 20, y: trebleBottom - 30), context: &context, font: .system(size: 72), color: .primary)
            drawText("LEFT HAND", at: CGPoint(x: 16, y: 164), context: &context, font: .caption2.weight(.bold), color: .secondary)
            drawText("𝄢", at: CGPoint(x: left + 24, y: bassBottom - 27), context: &context, font: .system(size: 62), color: .primary)

            let displayedMoments = moments.isEmpty && !notes.isEmpty ? [ScoreMoment(id: UUID(), notes: notes)] : moments
            for (index, moment) in displayedMoments.enumerated() {
                let usableLeft = left + 105
                let usableWidth = right - usableLeft - 24
                let x = usableLeft + usableWidth * (CGFloat(index) + 0.5) / CGFloat(max(displayedMoments.count, 1))
                drawNotes(moment.notes.filter { $0.midi >= 60 }, context: &context, x: x, staffBottom: trebleBottom, bottomLineDiatonic: 30, gap: lineGap, showLabel: displayedMoments.count == 1)
                drawNotes(moment.notes.filter { $0.midi < 60 }, context: &context, x: x, staffBottom: bassBottom, bottomLineDiatonic: 18, gap: lineGap, showLabel: displayedMoments.count == 1)
            }

            if notes.isEmpty && moments.isEmpty {
                drawText("Play your FP-30", at: CGPoint(x: size.width * 0.59, y: size.height * 0.48), context: &context, font: .title3.weight(.medium), color: .secondary)
            }
        }
        .frame(minHeight: 292)
        .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.separator.opacity(0.7)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private var accessibilityDescription: String {
        let allNotes = moments.isEmpty ? notes : moments.flatMap(\.notes)
        let left = allNotes.filter { $0.midi < 60 }.map { noteName($0.midi) }.joined(separator: ", ")
        let right = allNotes.filter { $0.midi >= 60 }.map { noteName($0.midi) }.joined(separator: ", ")
        return "Left hand: \(left.isEmpty ? "none" : left). Right hand: \(right.isEmpty ? "none" : right)."
    }

    private func drawStaff(context: inout GraphicsContext, left: CGFloat, right: CGFloat, bottom: CGFloat, gap: CGFloat) {
        var path = Path()
        for line in 0..<5 {
            let y = bottom - CGFloat(line) * gap
            path.move(to: CGPoint(x: left, y: y))
            path.addLine(to: CGPoint(x: right, y: y))
        }
        context.stroke(path, with: .color(.primary.opacity(0.72)), lineWidth: 1)
    }

    private func drawBrace(context: inout GraphicsContext, x: CGFloat, top: CGFloat, bottom: CGFloat) {
        var bar = Path()
        bar.move(to: CGPoint(x: x + 9, y: top))
        bar.addLine(to: CGPoint(x: x + 9, y: bottom))
        context.stroke(bar, with: .color(.primary.opacity(0.8)), lineWidth: 2)
        drawText("{", at: CGPoint(x: x - 1, y: (top + bottom) / 2), context: &context, font: .system(size: 52), color: .primary)
    }

    private func drawNotes(_ played: [PlayedNote], context: inout GraphicsContext, x: CGFloat, staffBottom: CGFloat, bottomLineDiatonic: Int, gap: CGFloat, showLabel: Bool) {
        let sorted = played.sorted { $0.midi < $1.midi }
        for (index, playedNote) in sorted.enumerated() {
            let midi = Int(playedNote.midi)
            let octave = midi / 12 - 1
            let degree = letterDegree[midi % 12]
            let diatonic = octave * 7 + degree
            let steps = diatonic - bottomLineDiatonic
            let y = staffBottom - CGFloat(steps) * gap / 2
            let closeToPrevious = index > 0 && abs(midi - Int(sorted[index - 1].midi)) <= 2
            let noteX = x + (closeToPrevious ? 13 : 0)

            drawLedgerLines(context: &context, x: noteX, steps: steps, staffBottom: staffBottom, gap: gap)
            if sharpPitchClasses.contains(midi % 12) {
                drawText("♯", at: CGPoint(x: noteX - 25, y: y), context: &context, font: .system(size: 25), color: .primary)
            }
            let head = Path(ellipseIn: CGRect(x: noteX - 10, y: y - 7, width: 21, height: 14))
            context.fill(head, with: .color(Color.orange))
            context.stroke(head, with: .color(.primary.opacity(0.4)), lineWidth: 1)

            var stem = Path()
            if steps < 4 {
                stem.move(to: CGPoint(x: noteX + 10, y: y))
                stem.addLine(to: CGPoint(x: noteX + 10, y: y - 43))
            } else {
                stem.move(to: CGPoint(x: noteX - 10, y: y))
                stem.addLine(to: CGPoint(x: noteX - 10, y: y + 43))
            }
            context.stroke(stem, with: .color(.primary), lineWidth: 2)
            if showLabel { drawText(noteName(playedNote.midi), at: CGPoint(x: noteX + 44, y: y), context: &context, font: .caption.monospaced().weight(.semibold), color: .secondary) }
        }
    }

    private func drawLedgerLines(context: inout GraphicsContext, x: CGFloat, steps: Int, staffBottom: CGFloat, gap: CGFloat) {
        var path = Path()
        if steps <= -2 {
            for ledgerStep in stride(from: -2, through: steps, by: -2) {
                let y = staffBottom - CGFloat(ledgerStep) * gap / 2
                path.move(to: CGPoint(x: x - 16, y: y)); path.addLine(to: CGPoint(x: x + 16, y: y))
            }
        } else if steps >= 10 {
            for ledgerStep in stride(from: 10, through: steps, by: 2) {
                let y = staffBottom - CGFloat(ledgerStep) * gap / 2
                path.move(to: CGPoint(x: x - 16, y: y)); path.addLine(to: CGPoint(x: x + 16, y: y))
            }
        }
        context.stroke(path, with: .color(.primary.opacity(0.8)), lineWidth: 1)
    }

    private func drawText(_ value: String, at point: CGPoint, context: inout GraphicsContext, font: Font, color: Color) {
        context.draw(context.resolve(Text(value).font(font).foregroundColor(color)), at: point, anchor: .center)
    }
}

final class MIDIManager: ObservableObject, @unchecked Sendable {
    @Published private(set) var activeNotes: [PlayedNote] = []
    @Published private(set) var recentNotes: [UInt8] = []
    @Published private(set) var sourceNames: [String] = []
    @Published private(set) var status = "Looking for MIDI devices…"

    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var connectedSources = Set<MIDIEndpointRef>()
    private var activeByNumber: [UInt8: PlayedNote] = [:]
    var onMIDIEvent: ((UInt8, UInt8, UInt8) -> Void)?
#if os(macOS)
    private var bluetoothWindow: CABTLEMIDIWindowController?
#endif

    init() {
        let manager = Unmanaged.passUnretained(self).toOpaque()
        MIDIClientCreateWithBlock("Keylight" as CFString, &client) { [weak self] _ in
            DispatchQueue.main.async { self?.refreshSources() }
        }
        MIDIInputPortCreate(client, "Keylight Input" as CFString, { packetList, refCon, _ in
            guard let refCon else { return }
            let owner = Unmanaged<MIDIManager>.fromOpaque(refCon).takeUnretainedValue()
            var packet = packetList.pointee.packet
            for _ in 0..<packetList.pointee.numPackets {
                let bytes = Mirror(reflecting: packet.data).children.compactMap { $0.value as? UInt8 }
                var index = 0
                while index + 2 < min(bytes.count, Int(packet.length)) {
                    owner.receive(status: bytes[index], note: bytes[index + 1], velocity: bytes[index + 2])
                    index += 3
                }
                packet = MIDIPacketNext(&packet).pointee
            }
        }, manager, &inputPort)
        refreshSources()
    }

    deinit {
        MIDIPortDispose(inputPort)
        MIDIClientDispose(client)
    }

    func refreshSources() {
        var foundNames: [String] = []
        let count = MIDIGetNumberOfSources()
        for index in 0..<count {
            let source = MIDIGetSource(index)
            guard source != 0 else { continue }
            var unmanagedName: Unmanaged<CFString>?
            let name: String
            if MIDIObjectGetStringProperty(source, kMIDIPropertyDisplayName, &unmanagedName) == noErr,
               let value = unmanagedName?.takeRetainedValue() {
                name = value as String
            } else {
                name = "MIDI device \(index + 1)"
            }
            foundNames.append(name)
            if !connectedSources.contains(source) {
                MIDIPortConnectSource(inputPort, source, nil)
                connectedSources.insert(source)
            }
        }
        sourceNames = foundNames
        if let roland = foundNames.first(where: { $0.localizedCaseInsensitiveContains("Roland") || $0.localizedCaseInsensitiveContains("FP-30") }) {
            status = "Connected to \(roland)"
        } else if let first = foundNames.first {
            status = "Listening to \(first)"
        } else {
            status = "No MIDI piano found"
        }
    }

    func openBluetoothSetup() {
#if os(macOS)
        if bluetoothWindow == nil { bluetoothWindow = CABTLEMIDIWindowController() }
        bluetoothWindow?.showWindow(nil)
        bluetoothWindow?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
#endif
    }

    func clearHistory() { recentNotes = [] }

    private func receive(status: UInt8, note: UInt8, velocity: UInt8) {
        let command = status & 0xF0
        guard command == 0x80 || command == 0x90 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let isOn = command == 0x90 && velocity > 0
            self.onMIDIEvent?(status, note, velocity)
            if isOn {
                self.activeByNumber[note] = PlayedNote(midi: note, velocity: velocity)
                self.recentNotes.insert(note, at: 0)
                self.recentNotes = Array(self.recentNotes.prefix(10))
            } else {
                self.activeByNumber.removeValue(forKey: note)
            }
            self.activeNotes = self.activeByNumber.values.sorted { $0.midi < $1.midi }
        }
    }
}

struct ContentView: View {
    @StateObject private var midi = MIDIManager()
    @StateObject private var score = ScoreRecorder()
#if os(iOS)
    @State private var showingBluetooth = false
#endif

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Keylight", systemImage: "pianokeys")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                Spacer()
                Circle().fill(midi.sourceNames.isEmpty ? Color.secondary : Color.green).frame(width: 8, height: 8)
                Text(midi.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(24)

            if score.isRecording || !score.moments.isEmpty {
                ScoreSheetView(moments: score.moments, isRecording: score.isRecording)
                    .padding(.horizontal, 24)
            } else {
                GrandStaffView(notes: midi.activeNotes)
                    .padding(.horizontal, 24)
            }

            HStack(spacing: 12) {
                Button {
#if os(macOS)
                    midi.openBluetoothSetup()
#else
                    showingBluetooth = true
#endif
                } label: { Label("Bluetooth MIDI Setup", systemImage: "antenna.radiowaves.left.and.right") }
                    .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                Button { midi.refreshSources() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .controlSize(.large)
                Button {
                    if score.isRecording { score.stop() } else { score.start() }
                } label: {
                    Label(score.isRecording ? "Stop" : "Record Score", systemImage: score.isRecording ? "stop.fill" : "record.circle")
                }
                .buttonStyle(.borderedProminent).tint(score.isRecording ? .red : .primary).controlSize(.large)
                if !score.moments.isEmpty {
                    Button(role: .destructive) { score.clear() } label: { Label("Clear Score", systemImage: "trash") }
                        .controlSize(.large)
                }
                if score.isRecording { Text("\(score.moments.count) note groups").font(.callout.monospacedDigit()).foregroundStyle(.red) }
            }
            Spacer(minLength: 12)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("RECENT NOTES").font(.caption2.weight(.bold)).tracking(1.6).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { midi.clearHistory() }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(midi.recentNotes.isEmpty)
                }
                HStack(spacing: 8) {
                    if midi.recentNotes.isEmpty {
                        Text("Play your FP-30 and notes will appear here.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(midi.recentNotes.enumerated()), id: \.offset) { _, note in
                            Text(noteName(note)).font(.callout.monospaced().weight(.medium)).padding(.horizontal, 10).padding(.vertical, 6).background(.background, in: Capsule()).overlay(Capsule().stroke(.separator))
                        }
                    }
                    Spacer(minLength: 0)
                }.frame(height: 34).clipped()
            }
            .padding(20).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
            .padding(24)
        }
        .frame(minWidth: 760, minHeight: 680)
        .background(Color.keylightWindowBackground)
        .onAppear { midi.onMIDIEvent = { status, note, velocity in score.capture(status: status, note: note, velocity: velocity) } }
#if os(iOS)
        .sheet(isPresented: $showingBluetooth) { BluetoothMIDIPicker() }
#endif
    }

}

private struct ScoreSheetView: View {
    let moments: [ScoreMoment]
    let isRecording: Bool

    private var lines: [[ScoreMoment]] {
        stride(from: 0, to: moments.count, by: 8).map { Array(moments[$0..<min($0 + 8, moments.count)]) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if moments.isEmpty {
                        GrandStaffView(moments: [])
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            GrandStaffView(moments: line).id(index)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .onChange(of: moments.count) { _ in
                guard !lines.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(lines.count - 1, anchor: .bottom) }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isRecording {
                Label("WRITING SCORE", systemImage: "circle.fill").font(.caption2.bold()).foregroundStyle(.red).padding(12)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

#if os(iOS)
private struct BluetoothMIDIPicker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CABTMIDICentralViewController { CABTMIDICentralViewController() }
    func updateUIViewController(_ uiViewController: CABTMIDICentralViewController, context: Context) {}
}
#endif

@main
struct KeylightApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
            .defaultSize(width: 960, height: 760)
#if os(macOS)
        Settings { Text("Keylight connects to any MIDI input visible to macOS.").padding(30) }
#endif
    }
}
