import Foundation
import AVFoundation
import CoreAudio
import Synchronization

// MARK: - AsrDylib dynamic loader

private final class AsrDylib: @unchecked Sendable {
    static let shared = AsrDylib()

    private var handle: UnsafeMutableRawPointer?

    var spAsrVersion: (@convention(c) () -> Int32)?
    var spAsrLoad: (@convention(c) (UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> UnsafeMutableRawPointer?)?
    var spAsrTranscribe: (@convention(c) (UnsafeMutableRawPointer?, UnsafePointer<Float>?, UInt, UInt32, UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> UnsafeMutablePointer<CChar>?)?
    var spAsrFree: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?
    var spAsrStringFree: (@convention(c) (UnsafeMutablePointer<CChar>?) -> Void)?

    private init() {
        handle = Self.openDylib()
        guard let handle else { return }

        if let sym = dlsym(handle, "sp_asr_version") {
            spAsrVersion = unsafeBitCast(sym, to: (@convention(c) () -> Int32).self)
        }
        if let sym = dlsym(handle, "sp_asr_load") {
            spAsrLoad = unsafeBitCast(sym, to: (@convention(c) (UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> UnsafeMutableRawPointer?).self)
        }
        if let sym = dlsym(handle, "sp_asr_transcribe") {
            spAsrTranscribe = unsafeBitCast(sym, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafePointer<Float>?, UInt, UInt32, UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> UnsafeMutablePointer<CChar>?).self)
        }
        if let sym = dlsym(handle, "sp_asr_free") {
            spAsrFree = unsafeBitCast(sym, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)
        }
        if let sym = dlsym(handle, "sp_asr_string_free") {
            spAsrStringFree = unsafeBitCast(sym, to: (@convention(c) (UnsafeMutablePointer<CChar>?) -> Void).self)
        }
    }

    private static func openDylib() -> UnsafeMutableRawPointer? {
        // 1) Environment variable SENDPOINT_ASR_DYLIB
        if let envPath = ProcessInfo.processInfo.environment["SENDPOINT_ASR_DYLIB"],
           let h = dlopen(envPath, RTLD_NOW) {
            return h
        }

        // 2) <Bundle.main.executableURL directory>/../Frameworks/libsendpoint_asr.dylib
        if let execURL = Bundle.main.executableURL {
            let candidate = execURL.deletingLastPathComponent().appendingPathComponent("../Frameworks/libsendpoint_asr.dylib").standardizedFileURL.path
            if let h = dlopen(candidate, RTLD_NOW) {
                return h
            }
        }

        // 3) Sibling/rpath using dladdr on a symbol in this module
        var info = Dl_info()
        let symbolPtr = unsafeBitCast(AsrDylib.init, to: UnsafeMutableRawPointer.self)
        if dladdr(symbolPtr, &info) != 0, let dylibPathPtr = info.dli_fname {
            let currentPath = String(cString: dylibPathPtr)
            let currentDir = (currentPath as NSString).deletingLastPathComponent
            let sibling = (currentDir as NSString).appendingPathComponent("libsendpoint_asr.dylib")
            if let h = dlopen(sibling, RTLD_NOW) {
                return h
            }
            let frameworksSibling = ((currentDir as NSString).deletingLastPathComponent as NSString).appendingPathComponent("Frameworks/libsendpoint_asr.dylib")
            if let h = dlopen(frameworksSibling, RTLD_NOW) {
                return h
            }
        }

        // 4) <cwd>/asr/target/release/libsendpoint_asr.dylib and debug
        let cwd = FileManager.default.currentDirectoryPath
        let releasePath = (cwd as NSString).appendingPathComponent("asr/target/release/libsendpoint_asr.dylib")
        if let h = dlopen(releasePath, RTLD_NOW) {
            return h
        }
        let debugPath = (cwd as NSString).appendingPathComponent("asr/target/debug/libsendpoint_asr.dylib")
        if let h = dlopen(debugPath, RTLD_NOW) {
            return h
        }

        // Fallback standard dlopen search
        return dlopen("libsendpoint_asr.dylib", RTLD_NOW)
    }
}

@MainActor
final class QwenSpeech {
    let meter = Meter()
    private var engine = AVAudioEngine()
    private var device = AudioDeviceID(kAudioObjectUnknown)
    private let lock = NSLock()
    private var format: AVAudioFormat {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _format
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _format = newValue
        }
    }
    private var _format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    
    private var enginePtr: UnsafeMutableRawPointer?
    private var loadTask: Task<Void, Never>?
    private var activeTake: Int32?
    
    private let sampleBuffer = SampleBuffer()

    var onVoiceState: (@Sendable (Int32, Int32, String) -> Void)?
    var onFinal: (@Sendable (Int32, String) -> Void)?

    nonisolated static func checkAsrLibraryLoaded() -> Bool {
        guard let fn = AsrDylib.shared.spAsrVersion else { return false }
        return fn() == 1
    }

    func loadModel(_ repoIDString: String) {
        loadTask?.cancel()
        loadTask = Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                onVoiceState?(3, 0, "Microphone access denied")
                return
            }
            useDefaultInput()
            onVoiceState?(0, 0, "")

            let dylib = AsrDylib.shared
            guard dylib.spAsrLoad != nil else {
                onVoiceState?(3, 0, "Voice model unavailable: libsendpoint_asr.dylib not loaded")
                return
            }

            let oldEnginePtr = self.enginePtr
            self.enginePtr = nil
            if let oldEnginePtr {
                dylib.spAsrFree?(oldEnginePtr)
            }

            let repoIDBox = UncheckedSendableBox(repoIDString)
            let loadResult: (addr: UInt, errMsg: String?) = await Task.detached {
                let repoID = repoIDBox.value
                let localLoad = AsrDylib.shared.spAsrLoad
                let localStringFree = AsrDylib.shared.spAsrStringFree
                var errPtr: UnsafeMutablePointer<CChar>? = nil
                let ptr = repoID.withCString { cRepo in
                    localLoad?(cRepo, &errPtr)
                }
                var errMsg: String? = nil
                if let errPtr {
                    errMsg = String(cString: errPtr)
                    localStringFree?(errPtr)
                }
                return (addr: UInt(bitPattern: ptr), errMsg: errMsg)
            }.value

            if let errMsg = loadResult.errMsg {
                onVoiceState?(3, 0, errMsg)
                return
            }

            let resultPtr = UnsafeMutableRawPointer(bitPattern: loadResult.addr)

            if Task.isCancelled {
                if let resultPtr {
                    dylib.spAsrFree?(resultPtr)
                }
                return
            }

            if let resultPtr {
                self.enginePtr = resultPtr
                onVoiceState?(2, 0, "")
            } else {
                onVoiceState?(3, 0, "Voice model unavailable: failed to load model")
            }
        }
    }

    func start(take: Int32) {
        sampleBuffer.lock.lock()
        sampleBuffer.accumulatedSamples.removeAll(keepingCapacity: true)
        sampleBuffer.lock.unlock()

        activeTake = take
        useDefaultInput()

        let micFormat = engine.inputNode.inputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: format) else { return }

        let tapMeter = meter
        let sampleBuffer = self.sampleBuffer
        let targetFormat = self.format

        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: micFormat) { @Sendable buffer, _ in
            if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                var sum: Float = 0
                let count = Int(buffer.frameLength)
                for i in 0..<count { sum += samples[i] * samples[i] }
                let db = 10 * log10(max(sum / Float(count), 1e-10))
                tapMeter.set(min(max((db + 55) / 45, 0), 1))
            }

            let ratio = 16000.0 / buffer.format.sampleRate
            let currentFormat = targetFormat
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let converted = AVAudioPCMBuffer(pcmFormat: currentFormat, frameCapacity: capacity) else { return }

            let supplied = Ref(false)
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if supplied.value { status.pointee = .noDataNow; return nil }
                supplied.value = true
                status.pointee = .haveData
                return buffer
            }

            if error == nil, converted.frameLength > 0, let channelData = converted.floatChannelData?[0] {
                let frameCount = Int(converted.frameLength)
                let frameSlice = Array(UnsafeBufferPointer(start: channelData, count: frameCount))
                sampleBuffer.lock.lock()
                sampleBuffer.accumulatedSamples.append(contentsOf: frameSlice)
                sampleBuffer.lock.unlock()
            }
        }

        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
        }
    }

    func stop(take: Int32, quote: String) {
        guard activeTake == take else { return }
        stopMic()

        sampleBuffer.lock.lock()
        let samples = sampleBuffer.accumulatedSamples
        sampleBuffer.accumulatedSamples.removeAll(keepingCapacity: true)
        sampleBuffer.lock.unlock()

        activeTake = nil

        guard samples.count >= 800 else {
            onFinal?(take, "")
            return
        }

        let engineAddr = UInt(bitPattern: enginePtr)
        let onFinalCallback = onFinal
        guard engineAddr != 0, AsrDylib.shared.spAsrTranscribe != nil, AsrDylib.shared.spAsrStringFree != nil else {
            onFinal?(take, "")
            return
        }

        Task.detached {
            var errPtr: UnsafeMutablePointer<CChar>? = nil
            let localEnginePtr = UncheckedSendablePtr(UnsafeMutableRawPointer(bitPattern: engineAddr))
            let localTranscribe = AsrDylib.shared.spAsrTranscribe
            let localStringFree = AsrDylib.shared.spAsrStringFree
            let resultCStr = quote.withCString { cQuote in
                samples.withUnsafeBufferPointer { sampleBuf in
                    localTranscribe?(localEnginePtr.ptr, sampleBuf.baseAddress, UInt(samples.count), 16_000, cQuote, &errPtr)
                }
            }

            if let errPtr {
                localStringFree?(errPtr)
            }

            var text = ""
            if let resultCStr {
                text = String(cString: resultCStr)
                localStringFree?(resultCStr)
            }

            Task { @MainActor in
                onFinalCallback?(take, text)
            }
        }
    }

    func cancel() {
        stopMic()
        activeTake = nil
        sampleBuffer.lock.lock()
        sampleBuffer.accumulatedSamples.removeAll(keepingCapacity: true)
        sampleBuffer.lock.unlock()
    }

    private func stopMic() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        meter.set(0)
    }

    private func useDefaultInput() {
        let now = defaultInputDevice()
        guard now != device else { return }
        engine = AVAudioEngine()
        if let unit = engine.inputNode.audioUnit {
            var id = now
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        device = now
        engine.prepare()
    }
}

private func defaultInputDevice() -> AudioDeviceID {
    var id = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return id
}

nonisolated final class Meter: Sendable {
    private let bits = Atomic<UInt32>(0)
    var level: Float { Float(bitPattern: bits.load(ordering: .relaxed)) }
    func set(_ level: Float) { bits.store(level.bitPattern, ordering: .relaxed) }
}

nonisolated final class SampleBuffer: @unchecked Sendable {
    let lock = NSLock()
    var accumulatedSamples: [Float] = []
}

struct UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

struct UncheckedSendablePtr: @unchecked Sendable {
    let ptr: UnsafeMutableRawPointer?
    init(_ ptr: UnsafeMutableRawPointer?) { self.ptr = ptr }
}

final class Ref<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}


