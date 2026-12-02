import CoreMIDI
import Foundation

struct MIDIError: LocalizedError {
    let operation: String
    let status: OSStatus

    var errorDescription: String? { "\(operation) failed (MIDI \(status))." }
}

final class Launchpad {
    private var client: MIDIClientRef = 0
    private var port: MIDIPortRef = 0
    private var inputPort: MIDIPortRef = 0
    private var source: MIDIEndpointRef = 0
    private var endpoint: MIDIEndpointRef = 0
    private var lastFrame: [UInt8] = []

    init(onInput: @escaping @Sendable ([UInt8]) -> Void) throws {
        try check(MIDIClientCreateWithBlock("LP Clock" as CFString, &client, nil), "Create MIDI client")
        do {
            try check(MIDIOutputPortCreate(client, "Clock lights" as CFString, &port), "Create MIDI port")
            try check(MIDIInputPortCreateWithBlock(client, "Clock controls" as CFString, &inputPort) { packets, _ in
                var bytes: [UInt8] = []
                var packet = UnsafeRawPointer(packets)
                    .advanced(by: MemoryLayout<MIDIPacketList>.offset(of: \.packet)!)
                    .assumingMemoryBound(to: MIDIPacket.self)
                for _ in 0..<packets.pointee.numPackets {
                    let data = UnsafeRawPointer(packet)
                        .advanced(by: MemoryLayout<MIDIPacket>.offset(of: \.data)!)
                        .assumingMemoryBound(to: UInt8.self)
                    bytes += UnsafeBufferPointer(start: data, count: Int(packet.pointee.length))
                    packet = UnsafePointer(MIDIPacketNext(packet))
                }
                onInput(bytes)
            }, "Create MIDI input")
        } catch {
            if port != 0 { MIDIPortDispose(port) }
            MIDIClientDispose(client)
            throw error
        }
    }

    deinit {
        MIDIPortDispose(inputPort)
        MIDIPortDispose(port)
        MIDIClientDispose(client)
    }

    func show(_ frame: ClockFrame) throws -> Bool {
        let destination = findDevice()
        guard destination != 0 else {
            if source != 0 { MIDIPortDisconnectSource(inputPort, source) }
            source = 0
            endpoint = 0
            lastFrame = []
            return false
        }

        do {
            // Re-enter Programmer mode after a USB reconnect.
            if destination != endpoint {
                endpoint = destination
                lastFrame = []
                try send([0x0E, 1])
                try send(ClockFrame.clearMessage)
            }

            // Retry input discovery too: CoreMIDI may announce it after the output.
            let input = findDevice(input: true)
            if input != source {
                if source != 0 { MIDIPortDisconnectSource(inputPort, source) }
                source = 0
                if input != 0 {
                    try check(MIDIPortConnectSource(inputPort, input, nil), "Connect MIDI input")
                    source = input
                }
            }

            let message = frame.message
            if message != lastFrame {
                try send(message)
                lastFrame = message
            }
            return true
        } catch {
            endpoint = 0
            lastFrame = []
            throw error
        }
    }

    func stop() throws {
        guard endpoint != 0 else { return }
        defer {
            endpoint = 0
            lastFrame = []
        }

        // Attempt the mode switch even if clearing the grid fails.
        var failure: Error?
        do { try send(ClockFrame.clearMessage) } catch { failure = error }
        do { try send([0x0E, 0]) } catch { failure = error }
        if let failure { throw failure }
    }

    private func findDevice(input: Bool = false) -> MIDIEndpointRef {
        let count = input ? MIDIGetNumberOfSources() : MIDIGetNumberOfDestinations()
        for index in 0..<count {
            let candidate = input ? MIDIGetSource(index) : MIDIGetDestination(index)
            var name: Unmanaged<CFString>?
            guard MIDIObjectGetStringProperty(candidate, kMIDIPropertyDisplayName, &name) == noErr,
                  let name else { continue }
            let text = name.takeRetainedValue() as String
            let match = input ? "LPMiniMK3 MIDI Out" : "LPMiniMK3 MIDI In"
            if text.contains(match) { return candidate }
        }
        return 0
    }

    private func send(_ payload: [UInt8]) throws {
        let bytes: [UInt8] = [0xF0, 0, 0x20, 0x29, 2, 0x0D] + payload + [0xF7]
        // CoreMIDI uses a variable-size packet list. Reserve room for the whole frame.
        let capacity = 1024
        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: capacity, alignment: MemoryLayout<MIDIPacketList>.alignment
        )
        defer { storage.deallocate() }
        let list = storage.bindMemory(to: MIDIPacketList.self, capacity: 1)
        let packet = MIDIPacketListInit(list)
        guard bytes.count + 32 <= capacity else {
            throw MIDIError(operation: "Build MIDI packet", status: -1)
        }
        _ = bytes.withUnsafeBufferPointer { buffer in
            MIDIPacketListAdd(list, capacity, packet, 0, buffer.count, buffer.baseAddress!)
        }
        try check(MIDISend(port, endpoint, list), "Send lights")
    }

    private func check(_ status: OSStatus, _ operation: String) throws {
        if status != noErr { throw MIDIError(operation: operation, status: status) }
    }
}
