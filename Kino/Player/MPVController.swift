import Foundation

enum MPVEvent {
    case double(String, Double)
    case flag(String, Bool)
    case int(String, Int64)
    case fileLoaded
    case endFile(error: String?)
}

final class MPVController: @unchecked Sendable {
    let handle: OpaquePointer
    private(set) var renderContext: OpaquePointer?
    private(set) var renderError: String?
    var onEvent: ((MPVEvent) -> Void)?

    private let eventQueue = DispatchQueue(label: "de.elou.kino.mpv.events")
    private let loadLock = NSLock()
    private var destroyed = false
    private var pendingLoad: String?

    init?(audio: Bool = true) {
        guard let created = mpv_create() else { return nil }
        handle = created
        if !audio {
            mpv_set_option_string(handle, "ao", "null")
        }

        let options: [(String, String)] = [
            ("vo", "libmpv"),
            ("hwdec", "auto-safe"),
            ("keep-open", "yes"),
            ("idle", "yes"),
            ("terminal", "no"),
            ("config", "no"),
            ("input-default-bindings", "no"),
            ("input-vo-keyboard", "no"),
            ("ytdl", "no"),
            ("audio-client-name", "Kino"),
            ("sub-auto", "fuzzy"),
            ("alang", "de,ger,deu,en,eng"),
            ("slang", "de,ger,deu")
        ]
        for (name, value) in options {
            mpv_set_option_string(handle, name, value)
        }
        if let logs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs/Kino", isDirectory: true) {
            try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
            mpv_set_option_string(handle, "log-file", logs.appendingPathComponent("player.log").path)
        }

        guard mpv_initialize(handle) >= 0 else {
            mpv_terminate_destroy(handle)
            return nil
        }

        let observed: [(String, mpv_format)] = [
            ("time-pos", MPV_FORMAT_DOUBLE),
            ("duration", MPV_FORMAT_DOUBLE),
            ("volume", MPV_FORMAT_DOUBLE),
            ("pause", MPV_FORMAT_FLAG),
            ("eof-reached", MPV_FORMAT_FLAG),
            ("track-list/count", MPV_FORMAT_INT64)
        ]
        for (name, format) in observed {
            mpv_observe_property(handle, 0, name, format)
        }

        mpv_set_wakeup_callback(handle, { context in
            guard let context else { return }
            let controller = Unmanaged<MPVController>.fromOpaque(context).takeUnretainedValue()
            controller.eventQueue.async {
                controller.drainEvents()
            }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func command(_ arguments: [String]) {
        guard !destroyed else { return }
        Self.run(handle, arguments)
    }

    func load(_ target: String) {
        loadLock.lock()
        let ready = renderContext != nil
        if !ready {
            pendingLoad = target
        }
        loadLock.unlock()
        if ready {
            command(["loadfile", target, "replace"])
        }
    }

    func setProperty(_ name: String, _ value: String) {
        guard !destroyed else { return }
        mpv_set_property_string(handle, name, value)
    }

    func string(_ name: String) -> String? {
        guard !destroyed, let raw = mpv_get_property_string(handle, name) else { return nil }
        defer { mpv_free(raw) }
        return String(cString: raw)
    }

    func createRenderContext() -> Bool {
        guard !destroyed else { return false }
        guard renderContext == nil else { return true }

        var initParams = mpv_opengl_init_params()
        initParams.get_proc_address = { _, name in
            guard let name,
                  let symbol = CFStringCreateWithCString(kCFAllocatorDefault, name, CFStringBuiltInEncodings.ASCII.rawValue),
                  let bundle = CFBundleGetBundleWithIdentifier("com.apple.opengl" as CFString)
            else { return nil }
            return CFBundleGetFunctionPointerForName(bundle, symbol)
        }

        guard let api = strdup("opengl") else { return false }
        defer { free(api) }

        var context: OpaquePointer?
        let result = withUnsafeMutablePointer(to: &initParams) { initPointer -> Int32 in
            var params = [
                mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(api)),
                mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: UnsafeMutableRawPointer(initPointer)),
                mpv_render_param()
            ]
            return mpv_render_context_create(&context, handle, &params)
        }
        guard result >= 0, let context else {
            renderError = String(cString: mpv_error_string(result))
            return false
        }
        loadLock.lock()
        renderContext = context
        let pending = pendingLoad
        pendingLoad = nil
        loadLock.unlock()
        if let pending {
            command(["loadfile", pending, "replace"])
        }
        return true
    }

    func setUpdateCallback(_ callback: mpv_render_update_fn?, context: UnsafeMutableRawPointer?) {
        guard let renderContext else { return }
        mpv_render_context_set_update_callback(renderContext, callback, context)
    }

    @discardableResult
    func render(fbo: Int32, width: Int32, height: Int32) -> Int32 {
        guard let renderContext else { return -999 }
        var target = mpv_opengl_fbo()
        target.fbo = fbo
        target.w = width
        target.h = height
        var flip: Int32 = 1
        return withUnsafeMutablePointer(to: &target) { targetPointer in
            withUnsafeMutablePointer(to: &flip) { flipPointer in
                var params = [
                    mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: UnsafeMutableRawPointer(targetPointer)),
                    mpv_render_param(type: MPV_RENDER_PARAM_FLIP_Y, data: UnsafeMutableRawPointer(flipPointer)),
                    mpv_render_param()
                ]
                return mpv_render_context_render(renderContext, &params)
            }
        }
    }

    func renderUpdateFlags() -> UInt64 {
        guard let renderContext else { return 0 }
        return mpv_render_context_update(renderContext)
    }

    func freeRenderContext() {
        guard let renderContext else { return }
        mpv_render_context_set_update_callback(renderContext, nil, nil)
        mpv_render_context_free(renderContext)
        self.renderContext = nil
    }

    func destroy() {
        guard !destroyed else { return }
        destroyed = true
        onEvent = nil
        mpv_set_wakeup_callback(handle, nil, nil)
        mpv_terminate_destroy(handle)
    }

    private func drainEvents() {
        while !destroyed {
            guard let event = mpv_wait_event(handle, 0) else { return }
            let id = event.pointee.event_id
            if id == MPV_EVENT_NONE || id == MPV_EVENT_SHUTDOWN { return }
            guard let parsed = Self.parse(event.pointee) else { continue }
            DispatchQueue.main.async { [weak self] in
                self?.onEvent?(parsed)
            }
        }
    }

    private static func parse(_ event: mpv_event) -> MPVEvent? {
        switch event.event_id {
        case MPV_EVENT_PROPERTY_CHANGE:
            guard let data = event.data else { return nil }
            let property = data.assumingMemoryBound(to: mpv_event_property.self).pointee
            guard let rawName = property.name, let value = property.data else { return nil }
            let name = String(cString: rawName)
            switch property.format {
            case MPV_FORMAT_DOUBLE:
                return .double(name, value.assumingMemoryBound(to: Double.self).pointee)
            case MPV_FORMAT_FLAG:
                return .flag(name, value.assumingMemoryBound(to: Int32.self).pointee != 0)
            case MPV_FORMAT_INT64:
                return .int(name, value.assumingMemoryBound(to: Int64.self).pointee)
            default:
                return nil
            }
        case MPV_EVENT_FILE_LOADED:
            return .fileLoaded
        case MPV_EVENT_END_FILE:
            guard let data = event.data else { return .endFile(error: nil) }
            let end = data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
            if end.reason == MPV_END_FILE_REASON_ERROR, let message = mpv_error_string(end.error) {
                return .endFile(error: String(cString: message))
            }
            return .endFile(error: nil)
        default:
            return nil
        }
    }

    static func run(_ handle: OpaquePointer, _ arguments: [String]) {
        var pointers: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
        pointers.append(nil)
        defer { pointers.forEach { free($0) } }
        pointers.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            base.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: buffer.count) { rebound in
                _ = mpv_command(handle, rebound)
            }
        }
    }

    static func selfTest(file: String) -> Bool {
        guard let handle = mpv_create() else {
            print("Selbsttest: mpv_create fehlgeschlagen")
            return false
        }
        defer { mpv_terminate_destroy(handle) }
        mpv_set_option_string(handle, "vo", "null")
        mpv_set_option_string(handle, "ao", "null")
        mpv_set_option_string(handle, "terminal", "no")
        mpv_set_option_string(handle, "config", "no")
        guard mpv_initialize(handle) >= 0 else {
            print("Selbsttest: mpv_initialize fehlgeschlagen")
            return false
        }
        run(handle, ["loadfile", file, "replace"])
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            guard let event = mpv_wait_event(handle, 1) else { continue }
            switch event.pointee.event_id {
            case MPV_EVENT_FILE_LOADED:
                print("Selbsttest: Datei geladen")
                return true
            case MPV_EVENT_END_FILE:
                print("Selbsttest: Wiedergabe beendet ohne Laden")
                return false
            default:
                continue
            }
        }
        print("Selbsttest: Zeitüberschreitung")
        return false
    }
}
