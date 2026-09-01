import SwiftUI
import CoreMIDI
import CoreAudioKit
import AppKit

private let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

private func noteName(_ note: UInt8) -> String {
    "\(noteNames[Int(note) % 12])\(Int(note) / 12 - 1)"
}

struct PlayedNote: Identifiable, Equatable {
    let midi: UInt8
    let velocity: UInt8
    var id: UInt8 { midi }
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
    private var bluetoothWindow: CABTLEMIDIWindowController?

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
        if bluetoothWindow == nil { bluetoothWindow = CABTLEMIDIWindowController() }
        bluetoothWindow?.showWindow(nil)
        bluetoothWindow?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func clearHistory() { recentNotes = [] }

    private func receive(status: UInt8, note: UInt8, velocity: UInt8) {
        let command = status & 0xF0
        guard command == 0x80 || command == 0x90 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let isOn = command == 0x90 && velocity > 0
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

            Spacer()
            Text("NOW PLAYING")
                .font(.caption2.weight(.bold)).tracking(2.2).foregroundStyle(.secondary)
            Group {
                if midi.activeNotes.isEmpty {
                    Text("—").foregroundStyle(.quaternary)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 22) {
                        ForEach(midi.activeNotes) { played in
                            HStack(alignment: .top, spacing: 7) {
                                Text(noteNames[Int(played.midi) % 12])
                                Text("\(Int(played.midi) / 12 - 1)")
                                    .font(.title3.monospaced()).foregroundStyle(.orange).padding(.top, 12)
                            }
                        }
                    }
                }
            }
            .font(.system(size: 112, weight: .semibold, design: .rounded))
            .minimumScaleFactor(0.42).lineLimit(1).frame(height: 150).padding(.horizontal, 30)

            HStack(spacing: 12) {
                Button { midi.openBluetoothSetup() } label: { Label("Bluetooth MIDI Setup", systemImage: "antenna.radiowaves.left.and.right") }
                    .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                Button { midi.refreshSources() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .controlSize(.large)
            }
            Spacer()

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
        .frame(minWidth: 720, minHeight: 540)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

@main
struct KeylightApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
            .defaultSize(width: 900, height: 650)
        Settings { Text("Keylight connects to any MIDI input visible to macOS.").padding(30) }
    }
}
