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

struct KeySignature: Identifiable, Hashable {
    let name: String
    let accidentals: Int
    var id: String { name }

    static let all: [KeySignature] = [
        .init(name: "C♭ major", accidentals: -7), .init(name: "G♭ major", accidentals: -6),
        .init(name: "D♭ major", accidentals: -5), .init(name: "A♭ major", accidentals: -4),
        .init(name: "E♭ major", accidentals: -3), .init(name: "B♭ major", accidentals: -2),
        .init(name: "F major", accidentals: -1), .init(name: "C major", accidentals: 0),
        .init(name: "G major", accidentals: 1), .init(name: "D major", accidentals: 2),
        .init(name: "A major", accidentals: 3), .init(name: "E major", accidentals: 4),
        .init(name: "B major", accidentals: 5), .init(name: "F♯ major", accidentals: 6),
        .init(name: "C♯ major", accidentals: 7)
    ]
    static let cMajor = all[7]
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

struct PracticeMeasure: Identifiable {
    let number: Int
    let moments: [ScoreMoment]
    var id: Int { number }
}

final class PracticeSession: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var measureIndex = 0
    @Published private(set) var momentIndex = 0
    @Published private(set) var matched: Set<UInt8> = []
    @Published private(set) var wrong: [PlayedNote] = []
    @Published private(set) var isComplete = false

    // Opening shown in the supplied score. Tied notes are represented only at their initial attack.
    let measures: [PracticeMeasure] = [
        PracticeMeasure(number: 1, moments: [moment([25, 37])]),
        PracticeMeasure(number: 2, moments: [
            moment([73, 80, 85, 92]), moment([73, 80, 85, 92]),
            moment([73, 80, 87, 94]), moment([73, 80, 87, 94])
        ]),
        PracticeMeasure(number: 3, moments: [
            moment([73, 80, 85, 92]), moment([73, 80, 85, 92]),
            moment([75, 82, 87, 94]), moment([75, 82, 87, 94]),
            moment([77, 84, 89, 96]), moment([77, 84, 89, 96])
        ])
    ]

    func start() {
        isActive = true; isComplete = false; measureIndex = 0; momentIndex = 0; matched = []; wrong = []
    }
    func stop() { isActive = false }

    func capture(status: UInt8, note: UInt8, velocity: UInt8) {
        guard isActive, !isComplete else { return }
        let command = status & 0xF0
        let isNoteOn = command == 0x90 && velocity > 0
        let isNoteOff = command == 0x80 || (command == 0x90 && velocity == 0)
        if isNoteOff {
            wrong.removeAll { $0.midi == note }
            return
        }
        guard isNoteOn else { return }
        let expected = Set(currentMoment.notes.map(\.midi))
        if expected.contains(note) { matched.insert(note) }
        else if !wrong.contains(where: { $0.midi == note }) { wrong.append(PlayedNote(midi: note, velocity: velocity)) }
        guard matched == expected else { return }
        let completedMeasure = measureIndex
        let completedMoment = momentIndex
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, self.isActive, self.measureIndex == completedMeasure, self.momentIndex == completedMoment else { return }
            self.advance()
        }
    }

    var currentMeasure: PracticeMeasure { measures[measureIndex] }
    private var currentMoment: ScoreMoment { currentMeasure.moments[momentIndex] }

    private func advance() {
        matched = []; wrong = []
        if momentIndex + 1 < currentMeasure.moments.count { momentIndex += 1; return }
        if measureIndex + 1 < measures.count { measureIndex += 1; momentIndex = 0; return }
        isComplete = true; isActive = false
    }
}

private func moment(_ notes: [UInt8]) -> ScoreMoment {
    ScoreMoment(id: UUID(), notes: notes.map { PlayedNote(midi: $0, velocity: 90) })
}

private struct GrandStaffView: View {
    let notes: [PlayedNote]
    let moments: [ScoreMoment]
    let keySignature: KeySignature
    let practiceMoment: Int?
    let matchedNotes: Set<UInt8>
    let wrongNotes: [PlayedNote]

    init(notes: [PlayedNote], keySignature: KeySignature) {
        self.notes = notes; self.moments = []; self.keySignature = keySignature
        self.practiceMoment = nil; self.matchedNotes = []; self.wrongNotes = []
    }
    init(moments: [ScoreMoment], keySignature: KeySignature, practiceMoment: Int? = nil, matchedNotes: Set<UInt8> = [], wrongNotes: [PlayedNote] = []) {
        self.notes = []; self.moments = moments; self.keySignature = keySignature
        self.practiceMoment = practiceMoment; self.matchedNotes = matchedNotes; self.wrongNotes = wrongNotes
    }

    var body: some View {
        Canvas { context, size in
            // Engraving-sized spacing makes line-versus-space placement legible.
            // The larger canvas still covers the FP-30's complete A0–C8 range.
            let lineGap: CGFloat = 14
            let left: CGFloat = 82
            let right = size.width - 28
            let trebleBottom: CGFloat = 205
            let bassBottom: CGFloat = 345

            drawStaff(context: &context, left: left, right: right, bottom: trebleBottom, gap: lineGap)
            drawStaff(context: &context, left: left, right: right, bottom: bassBottom, gap: lineGap)
            drawBrace(context: &context, x: left - 18, top: trebleBottom - lineGap * 4, bottom: bassBottom)

            drawText("RIGHT HAND", at: CGPoint(x: 24, y: 22), context: &context, font: .caption2.weight(.bold), color: .secondary)
            drawText("𝄞", at: CGPoint(x: left + 20, y: trebleBottom - 30), context: &context, font: .system(size: 72), color: .primary)
            drawText("LEFT HAND", at: CGPoint(x: 24, y: 265), context: &context, font: .caption2.weight(.bold), color: .secondary)
            drawText("𝄢", at: CGPoint(x: left + 24, y: bassBottom - 27), context: &context, font: .system(size: 62), color: .primary)
            drawKeySignature(context: &context, x: left + 60, staffBottom: trebleBottom, bottomLineDiatonic: 30, gap: lineGap)
            drawKeySignature(context: &context, x: left + 60, staffBottom: bassBottom, bottomLineDiatonic: 18, gap: lineGap)

            let displayedMoments = moments.isEmpty && !notes.isEmpty ? [ScoreMoment(id: UUID(), notes: notes)] : moments
            for (index, moment) in displayedMoments.enumerated() {
                let usableLeft = left + 145
                let usableWidth = right - usableLeft - 24
                let x = usableLeft + usableWidth * (CGFloat(index) + 0.5) / CGFloat(max(displayedMoments.count, 1))
                let baseColor: Color = practiceMoment == nil ? .orange : (index < practiceMoment! ? .green : .gray.opacity(0.5))
                let colors = index == practiceMoment ? Dictionary(uniqueKeysWithValues: matchedNotes.map { ($0, Color.green) }) : [:]
                let showCurrentLabel = displayedMoments.count == 1 || index == practiceMoment
                drawNotes(moment.notes.filter { $0.midi >= 60 }, context: &context, x: x, staffBottom: trebleBottom, bottomLineDiatonic: 30, gap: lineGap, showLabel: showCurrentLabel, baseColor: baseColor, noteColors: colors)
                drawNotes(moment.notes.filter { $0.midi < 60 }, context: &context, x: x, staffBottom: bassBottom, bottomLineDiatonic: 18, gap: lineGap, showLabel: showCurrentLabel, baseColor: baseColor, noteColors: colors)
                if index == practiceMoment {
                    drawNotes(wrongNotes.filter { $0.midi >= 60 }, context: &context, x: x + 14, staffBottom: trebleBottom, bottomLineDiatonic: 30, gap: lineGap, showLabel: false, baseColor: .red, noteColors: [:])
                    drawNotes(wrongNotes.filter { $0.midi < 60 }, context: &context, x: x + 14, staffBottom: bassBottom, bottomLineDiatonic: 18, gap: lineGap, showLabel: false, baseColor: .red, noteColors: [:])
                }
            }

            if notes.isEmpty && moments.isEmpty {
                drawText("Play your FP-30", at: CGPoint(x: size.width * 0.59, y: size.height * 0.48), context: &context, font: .title3.weight(.medium), color: .secondary)
            }
        }
        .frame(minHeight: 470)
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
        context.stroke(path, with: .color(.primary.opacity(0.82)), lineWidth: 1.35)
    }

    private func drawBrace(context: inout GraphicsContext, x: CGFloat, top: CGFloat, bottom: CGFloat) {
        var bar = Path()
        bar.move(to: CGPoint(x: x + 9, y: top))
        bar.addLine(to: CGPoint(x: x + 9, y: bottom))
        context.stroke(bar, with: .color(.primary.opacity(0.8)), lineWidth: 2)
        drawText("{", at: CGPoint(x: x - 1, y: (top + bottom) / 2), context: &context, font: .system(size: 52), color: .primary)
    }

    private func drawNotes(_ played: [PlayedNote], context: inout GraphicsContext, x: CGFloat, staffBottom: CGFloat, bottomLineDiatonic: Int, gap: CGFloat, showLabel: Bool, baseColor: Color, noteColors: [UInt8: Color]) {
        let sorted = played.sorted { $0.midi < $1.midi }
        for (index, playedNote) in sorted.enumerated() {
            let midi = Int(playedNote.midi)
            let octave = midi / 12 - 1
            let spelling = noteSpelling(midi)
            let degree = spelling.degree
            let diatonic = octave * 7 + degree
            let steps = diatonic - bottomLineDiatonic
            let y = staffBottom - CGFloat(steps) * gap / 2
            let closeToPrevious = index > 0 && abs(midi - Int(sorted[index - 1].midi)) <= 2
            let noteX = x + (closeToPrevious ? 13 : 0)

            drawLedgerLines(context: &context, x: noteX, steps: steps, staffBottom: staffBottom, gap: gap)
            if let accidental = spelling.accidental {
                drawText(accidental, at: CGPoint(x: noteX - 25, y: y), context: &context, font: .system(size: accidental == "♮" ? 23 : 25), color: .primary)
            }
            let head = Path(ellipseIn: CGRect(x: noteX - 12, y: y - 8, width: 25, height: 16))
            context.fill(head, with: .color(noteColors[playedNote.midi] ?? baseColor))
            context.stroke(head, with: .color(.primary.opacity(0.72)), lineWidth: 1.25)

            var stem = Path()
            if steps < 4 {
                stem.move(to: CGPoint(x: noteX + 12, y: y))
                stem.addLine(to: CGPoint(x: noteX + 12, y: y - 46))
            } else {
                stem.move(to: CGPoint(x: noteX - 12, y: y))
                stem.addLine(to: CGPoint(x: noteX - 12, y: y + 46))
            }
            context.stroke(stem, with: .color(.primary), lineWidth: 2.25)
            if showLabel {
                let placement = steps.isMultiple(of: 2) ? "line" : "space"
                drawText("\(displayName(midi)) · \(placement)", at: CGPoint(x: noteX + 55, y: y), context: &context, font: .caption.monospaced().weight(.bold), color: noteColors[playedNote.midi] ?? baseColor)
            }
        }
    }

    private func noteSpelling(_ midi: Int) -> (degree: Int, accidental: String?) {
        let pitch = midi % 12
        let naturals = [0, 2, 4, 5, 7, 9, 11]
        let useFlats = keySignature.accidentals < 0
        let degree: Int
        let actualAlteration: Int
        if let naturalDegree = naturals.firstIndex(of: pitch) {
            degree = naturalDegree; actualAlteration = 0
        } else if useFlats {
            let flatDegrees = [1: 1, 3: 2, 6: 4, 8: 5, 10: 6]
            degree = flatDegrees[pitch]!; actualAlteration = -1
        } else {
            let sharpDegrees = [1: 0, 3: 1, 6: 3, 8: 4, 10: 5]
            degree = sharpDegrees[pitch]!; actualAlteration = 1
        }
        let sharpOrder = [3, 0, 4, 1, 5, 2, 6]
        let flatOrder = [6, 2, 5, 1, 4, 0, 3]
        let alteredDegrees = keySignature.accidentals > 0 ? Array(sharpOrder.prefix(keySignature.accidentals)) : Array(flatOrder.prefix(-keySignature.accidentals))
        let keyAlteration = alteredDegrees.contains(degree) ? (keySignature.accidentals > 0 ? 1 : -1) : 0
        if actualAlteration == keyAlteration { return (degree, nil) }
        if actualAlteration == 0 { return (degree, "♮") }
        return (degree, actualAlteration > 0 ? "♯" : "♭")
    }

    private func displayName(_ midi: Int) -> String {
        let sharpNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        let flatNames = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]
        let names = keySignature.accidentals < 0 ? flatNames : sharpNames
        return "\(names[midi % 12])\(midi / 12 - 1)"
    }

    private func drawKeySignature(context: inout GraphicsContext, x: CGFloat, staffBottom: CGFloat, bottomLineDiatonic: Int, gap: CGFloat) {
        guard keySignature.accidentals != 0 else { return }
        let sharpDiatonics = [38, 35, 39, 36, 33, 37, 34]
        let flatDiatonics = [34, 37, 33, 36, 32, 35, 31]
        let source = keySignature.accidentals > 0 ? sharpDiatonics : flatDiatonics
        let symbol = keySignature.accidentals > 0 ? "♯" : "♭"
        for (index, trebleDiatonic) in source.prefix(abs(keySignature.accidentals)).enumerated() {
            let diatonic = staffBottom > 150 ? trebleDiatonic - 12 : trebleDiatonic
            let y = staffBottom - CGFloat(diatonic - bottomLineDiatonic) * gap / 2
            drawText(symbol, at: CGPoint(x: x + CGFloat(index) * 13, y: y), context: &context, font: .system(size: 22), color: .primary)
        }
    }

    private func drawLedgerLines(context: inout GraphicsContext, x: CGFloat, steps: Int, staffBottom: CGFloat, gap: CGFloat) {
        var path = Path()
        if steps <= -2 {
            for ledgerStep in stride(from: -2, through: steps, by: -2) {
                let y = staffBottom - CGFloat(ledgerStep) * gap / 2
                path.move(to: CGPoint(x: x - 19, y: y)); path.addLine(to: CGPoint(x: x + 19, y: y))
            }
        } else if steps >= 10 {
            for ledgerStep in stride(from: 10, through: steps, by: 2) {
                let y = staffBottom - CGFloat(ledgerStep) * gap / 2
                path.move(to: CGPoint(x: x - 19, y: y)); path.addLine(to: CGPoint(x: x + 19, y: y))
            }
        }
        context.stroke(path, with: .color(.primary.opacity(0.9)), lineWidth: 1.35)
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
    @StateObject private var practice = PracticeSession()
    @State private var keySignature = KeySignature.cMajor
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

            if practice.isActive || practice.isComplete {
                PracticeView(session: practice, keySignature: keySignature)
                    .padding(.horizontal, 24)
            } else if score.isRecording || !score.moments.isEmpty {
                ScoreSheetView(moments: score.moments, isRecording: score.isRecording, keySignature: keySignature)
                    .padding(.horizontal, 24)
            } else {
                GrandStaffView(notes: midi.activeNotes, keySignature: keySignature)
                    .padding(.horizontal, 24)
            }

            ScrollView(.horizontal, showsIndicators: false) {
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
                AccidentalKeyControl(keySignature: $keySignature)
                Button {
                    if score.isRecording { score.stop() } else { score.start() }
                } label: {
                    Label(score.isRecording ? "Stop" : "Record Score", systemImage: score.isRecording ? "stop.fill" : "record.circle")
                }
                .buttonStyle(.borderedProminent).tint(score.isRecording ? .red : .primary).controlSize(.large)
                Button {
                    if practice.isActive { practice.stop() }
                    else { score.stop(); keySignature = KeySignature.all.first(where: { $0.accidentals == -4 })!; practice.start() }
                } label: {
                    Label(practice.isActive ? "Exit Practice" : "Practice Opening", systemImage: "checkmark.circle")
                }
                .buttonStyle(.bordered).tint(.green).controlSize(.large)
                if !score.moments.isEmpty {
                    Button(role: .destructive) { score.clear() } label: { Label("Clear Score", systemImage: "trash") }
                        .controlSize(.large)
                }
                if score.isRecording { Text("\(score.moments.count) note groups").font(.callout.monospacedDigit()).foregroundStyle(.red) }
              }
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 12)

            if !practice.isActive && !practice.isComplete {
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
        }
        .frame(minWidth: 760, minHeight: 760)
        .background(Color.keylightWindowBackground)
        .onAppear {
            midi.onMIDIEvent = { status, note, velocity in
                score.capture(status: status, note: note, velocity: velocity)
                practice.capture(status: status, note: note, velocity: velocity)
            }
        }
#if os(iOS)
        .sheet(isPresented: $showingBluetooth) { BluetoothMIDIPicker() }
#endif
    }

}

private struct PracticeView: View {
    @ObservedObject var session: PracticeSession
    let keySignature: KeySignature

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.isComplete ? "Opening complete" : "Measure \(session.currentMeasure.number)")
                        .font(.headline)
                    Text(session.isComplete ? "Nice work — restart Practice Opening to play it again." : "Play the gray notes. Correct notes turn green; wrong notes appear red.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !session.isComplete {
                    Text("\(session.momentIndex + 1) / \(session.currentMeasure.moments.count)")
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            GrandStaffView(
                moments: session.currentMeasure.moments,
                keySignature: keySignature,
                practiceMoment: session.isComplete ? session.currentMeasure.moments.count : session.momentIndex,
                matchedNotes: session.matched,
                wrongNotes: session.wrong
            )
        }
        .frame(maxHeight: .infinity)
    }
}

private struct AccidentalKeyControl: View {
    @Binding var keySignature: KeySignature

    var body: some View {
        HStack(spacing: 4) {
            Button { changeAccidentals(by: -1) } label: {
                Text("♭").font(.title2).frame(width: 24)
            }
            .help("Add a flat")
            Button { keySignature = .cMajor } label: {
                VStack(spacing: 0) {
                    Text(keySignature.name).font(.caption.weight(.semibold)).lineLimit(1)
                    Text(signatureText).font(.caption2).foregroundStyle(.secondary).frame(height: 13)
                }
                .frame(width: 92)
            }
            .help("Reset to C major")
            Button { changeAccidentals(by: 1) } label: {
                Text("♯").font(.title2).frame(width: 24)
            }
            .help("Add a sharp")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Key signature: \(keySignature.name)")
    }

    private var signatureText: String {
        if keySignature.accidentals == 0 { return "♮" }
        return String(repeating: keySignature.accidentals > 0 ? "♯" : "♭", count: abs(keySignature.accidentals))
    }

    private func changeAccidentals(by delta: Int) {
        let next = max(-7, min(7, keySignature.accidentals + delta))
        if let key = KeySignature.all.first(where: { $0.accidentals == next }) { keySignature = key }
    }
}

private struct ScoreSheetView: View {
    let moments: [ScoreMoment]
    let isRecording: Bool
    let keySignature: KeySignature

    private var lines: [[ScoreMoment]] {
        stride(from: 0, to: moments.count, by: 8).map { Array(moments[$0..<min($0 + 8, moments.count)]) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if moments.isEmpty {
                        GrandStaffView(moments: [], keySignature: keySignature)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            GrandStaffView(moments: line, keySignature: keySignature).id(index)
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
            .defaultSize(width: 1040, height: 840)
#if os(macOS)
        Settings { Text("Keylight connects to any MIDI input visible to macOS.").padding(30) }
#endif
    }
}
