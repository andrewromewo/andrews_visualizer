import AppKit
import CoreAudio
import os

/// The most recent stretch of mono audio, shared between the audio and render threads.
final class SampleBuffer {
    static let capacity = 16384
    private struct State {
        var data = [Float](repeating: 0, count: SampleBuffer.capacity)
        var head = 0
        var sampleRate: Double = 44100
        var lastSound = Date.distantPast
        var lastWrite = Date.distantPast
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var sampleRate: Double {
        get { state.withLock { $0.sampleRate } }
        set { state.withLock { $0.sampleRate = newValue } }
    }
    /// Last time a non-zero sample arrived. Without permission, macOS delivers pure zeros.
    var lastSound: Date { state.withLock { $0.lastSound } }

    func write(_ samples: [Float]) {
        let now = Date()
        let audible = samples.contains { abs($0) > 1e-6 }
        state.withLock { s in
            for v in samples {
                s.data[s.head] = v
                s.head = (s.head + 1) % Self.capacity
            }
            s.lastWrite = now
            if audible { s.lastSound = now }
        }
    }

    /// Copies the newest samples into `out`, oldest first. Silent once audio stops arriving.
    func latest(into out: inout [Float]) {
        let n = out.count
        state.withLockUnchecked { s in
            guard Date().timeIntervalSince(s.lastWrite) < 0.25 else {
                for i in 0..<n { out[i] = 0 }
                return
            }
            var j = (s.head - n + Self.capacity) % Self.capacity
            for i in 0..<n {
                out[i] = s.data[j]
                j = (j + 1) % Self.capacity
            }
        }
    }
}

/// Listens to the output of Music or Spotify, whichever is followed, and nothing else, through a Core Audio
/// process tap. Reconnects by itself when they open or quit, or permission is granted late.
final class AudioTap {
    let buffer = SampleBuffer()

    private let control = DispatchQueue(label: "visualizer.tap.control")
    private let io = DispatchQueue(label: "visualizer.tap.io", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var source: Player?    // nil for either
    private var processes: [AudioObjectID] = []
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private var connectedAt = Date.distantPast

    func start() {
        let t = DispatchSource.makeTimerSource(queue: control)
        t.schedule(deadline: .now(), repeating: 1.5)
        t.setEventHandler { [weak self] in self?.check() }
        t.resume()
        timer = t
    }

    /// Hears only this app, or either if nil.
    func follow(_ player: Player?) {
        control.async { [self] in
            guard player != source else { return }
            source = player
            if connectedAt != .distantPast { check() }   // otherwise the first check will use it
        }
    }

    func stop() {
        // Connecting blocks while macOS shows its permission prompt, so don't wait
        // forever: the system cleans up the tap when the app exits anyway.
        let done = DispatchSemaphore(value: 0)
        control.async { [self] in
            timer?.cancel()
            disconnect()
            connectedAt = .distantPast
            done.signal()
        }
        _ = done.wait(timeout: .now() + 0.5)
    }

    private func check() {
        let current = Self.processes(of: source.map { [$0] } ?? Player.allCases)
        if current != processes { disconnect() }
        guard !current.isEmpty else { return }

        // A tap made before permission was granted can stay silent, so remake it.
        if tap != kAudioObjectUnknown,
           current.contains(where: Self.isPlaying),
           Date().timeIntervalSince(buffer.lastSound) > 6,
           Date().timeIntervalSince(connectedAt) > 6 {
            disconnect()
        }
        if tap == kAudioObjectUnknown {
            processes = current
            connectedAt = Date()
            if !connect(to: current) { disconnect() }
        }
    }

    private func connect(to processes: [AudioObjectID]) -> Bool {
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Andrew's Visualizer"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard Self.ok(AudioHardwareCreateProcessTap(description, &tap), "create tap") else { return false }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = Self.address(kAudioTapPropertyFormat)
        guard Self.ok(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format), "read format") else { return false }
        buffer.sampleRate = format.mSampleRate

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Andrew's Visualizer Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        guard Self.ok(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate), "create device") else { return false }

        let buffer = self.buffer
        let status = AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, io) { _, input, _, _, _ in
            let mono = Self.mono(input)
            if !mono.isEmpty { buffer.write(mono) }
        }
        return Self.ok(status, "create IO") && Self.ok(AudioDeviceStart(aggregate, ioProc), "start")
    }

    private func disconnect() {
        if aggregate != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(aggregate, ioProc)
                AudioDeviceDestroyIOProcID(aggregate, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        ioProc = nil
        aggregate = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        processes = []
    }

    /// Averages all channels, whether interleaved or in separate buffers (taps are Float32).
    private static func mono(_ list: UnsafePointer<AudioBufferList>) -> [Float] {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        var out: [Float] = []
        var total = 0
        for b in buffers {
            let channels = Int(b.mNumberChannels)
            guard channels > 0, let raw = b.mData else { continue }
            let frames = Int(b.mDataByteSize) / (4 * channels)
            let data = raw.assumingMemoryBound(to: Float.self)
            if out.isEmpty { out = [Float](repeating: 0, count: frames) }
            for f in 0..<min(frames, out.count) {
                for c in 0..<channels { out[f] += data[f * channels + c] }
            }
            total += channels
        }
        if total > 1 { for i in out.indices { out[i] /= Float(total) } }
        return out
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// Every process of these players that has opened an audio connection.
    private static func processes(of players: [Player]) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return [] }
        return all.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).filter { process in
            let id = bundleID(process)
            return players.contains { $0.owns(process: id) }
        }.sorted()
    }

    private static func bundleID(_ process: AudioObjectID) -> String {
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = address(kAudioProcessPropertyBundleID)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }

    private static func isPlaying(_ process: AudioObjectID) -> Bool {
        var value: UInt32 = 0
        var size: UInt32 = 4
        var address = address(kAudioProcessPropertyIsRunningOutput)
        AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)
        return value == 1
    }

    private static func ok(_ status: OSStatus, _ step: String) -> Bool {
        if status != noErr { NSLog("Audio tap: could not %@ (%d)", step, status) }
        return status == noErr
    }
}
