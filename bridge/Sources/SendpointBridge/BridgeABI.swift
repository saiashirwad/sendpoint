import Foundation
import ApplicationServices

// MARK: - Global State and Handlers
private nonisolated(unsafe) var speechManager: QwenSpeech?
private nonisolated(unsafe) var speechMeter: Meter?
private nonisolated(unsafe) var keysCallback: (@convention(c) (Int32, Bool) -> Void)?
private nonisolated(unsafe) var problemCallback: (@convention(c) (UnsafePointer<CChar>?) -> Void)?
private nonisolated(unsafe) var voiceStateCb: (@convention(c) (Int32, Int32, UnsafePointer<CChar>?) -> Void)?
private nonisolated(unsafe) var finalSpeechCb: (@convention(c) (Int32, UnsafePointer<CChar>?) -> Void)?

@_cdecl("sp_bridge_version")
public func sp_bridge_version() -> Int32 {
    return QwenSpeech.checkAsrLibraryLoaded() ? 1 : 0
}

@_cdecl("sp_string_free")
public func sp_string_free(_ ptr: UnsafeMutablePointer<CChar>?) {
    if let ptr {
        free(ptr)
    }
}

@MainActor
@_cdecl("sp_ax_trusted")
public func sp_ax_trusted(_ prompt: Bool) -> Bool {
    return Selection.isTrusted(prompt: prompt)
}

@MainActor
@_cdecl("sp_open_accessibility_settings")
public func sp_open_accessibility_settings() {
    Selection.openAccessibilitySettings()
}

@MainActor
@_cdecl("sp_selection_read")
public func sp_selection_read() -> UnsafeMutablePointer<CChar>? {
    guard let text = Selection.read() else { return nil }
    if text.isEmpty {
        return strdup("")
    }
    return strdup(text)
}

@MainActor
@_cdecl("sp_selection_copy_fallback")
public func sp_selection_copy_fallback(_ timeout: Double, _ cb: @convention(c) (UnsafePointer<CChar>?) -> Void) {
    Selection.copyViaKeystroke(timeout: timeout) { text in
        text.withCString { cb($0) }
    }
}

@MainActor
@_cdecl("sp_selection_paste")
public func sp_selection_paste(_ text: UnsafePointer<CChar>?) {
    guard let text else { return }
    Selection.paste(String(cString: text))
}

@MainActor
@_cdecl("sp_keys_install")
public func sp_keys_install(_ cb: @convention(c) (Int32, Bool) -> Void) {
    Keys.install { action, down in
        cb(action, down)
    }
}

@MainActor
@_cdecl("sp_keys_bind")
public func sp_keys_bind(_ codes: UnsafePointer<Int32>?, _ mods: UnsafePointer<Int32>?, _ names: UnsafePointer<UnsafePointer<CChar>?>?, _ count: Int32, _ problemCb: @convention(c) (UnsafePointer<CChar>?) -> Void) {
    guard let codes, let mods, let names, count > 0 else { return }
    var codeArray: [Int32] = []
    var modArray: [Int32] = []
    var nameArray: [String] = []
    for i in 0..<Int(count) {
        codeArray.append(codes[i])
        modArray.append(mods[i])
        if let namePtr = names[i] {
            nameArray.append(String(cString: namePtr))
        } else {
            nameArray.append("")
        }
    }
    let problems = Keys.bind(codes: codeArray, mods: modArray, names: nameArray)
    for problem in problems {
        problem.withCString { cstr in
            problemCb(cstr)
        }
    }
}

@_cdecl("sp_speech_init")
public func sp_speech_init(
    _ voiceCb: @convention(c) (Int32, Int32, UnsafePointer<CChar>?) -> Void,
    _ finalCb: @convention(c) (Int32, UnsafePointer<CChar>?) -> Void
) {
    voiceStateCb = voiceCb
    finalSpeechCb = finalCb
    MainActor.assumeIsolated {
        let speech = QwenSpeech()
        speech.onVoiceState = { state, pct, msg in
            msg.withCString { cstr in
                voiceStateCb?(state, pct, cstr)
            }
        }
        speech.onFinal = { take, text in
            text.withCString { cstr in
                finalSpeechCb?(take, cstr)
            }
        }
        speechManager = speech
        speechMeter = speech.meter
    }
}

@_cdecl("sp_speech_load_model")
public func sp_speech_load_model(_ repo: UnsafePointer<CChar>?) {
    guard let repo else { return }
    let repoString = String(cString: repo)
    Task { @MainActor in
        speechManager?.loadModel(repoString)
    }
}

@_cdecl("sp_speech_start")
public func sp_speech_start(_ take: Int32) {
    Task { @MainActor in
        speechManager?.start(take: take)
    }
}

@_cdecl("sp_speech_stop")
public func sp_speech_stop(_ take: Int32, _ quote: UnsafePointer<CChar>?) {
    let quoteString = quote.map { String(cString: $0) } ?? ""
    Task { @MainActor in
        speechManager?.stop(take: take, quote: quoteString)
    }
}

@_cdecl("sp_speech_cancel")
public func sp_speech_cancel() {
    Task { @MainActor in
        speechManager?.cancel()
    }
}

@_cdecl("sp_speech_level")
public func sp_speech_level() -> Float {
    return speechMeter?.level ?? 0.0
}
