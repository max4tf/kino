import AppKit
import OpenGL.GL3
import QuartzCore
import SwiftUI

final class MPVLayer: CAOpenGLLayer {
    nonisolated(unsafe) static var diagnose = false
    nonisolated(unsafe) static var drawCount = 0
    nonisolated(unsafe) static var coloredCount = 0
    nonisolated(unsafe) static var canDrawCount = 0
    nonisolated(unsafe) static var updateCount = 0
    nonisolated(unsafe) static var events: [String] = []

    let controller: MPVController
    private let renderQueue = DispatchQueue(label: "de.elou.kino.mpv.render")
    private var glContext: CGLContextObj?
    private let stateLock = NSLock()
    private var frameReady = false
    private var forceRedraw = true

    init(controller: MPVController) {
        self.controller = controller
        super.init()
        isAsynchronous = true
        needsDisplayOnBoundsChange = true
        backgroundColor = NSColor.black.cgColor
        autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    }

    override init(layer: Any) {
        guard let other = layer as? MPVLayer else {
            fatalError("Unerwartete Ebene")
        }
        controller = other.controller
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func copyCGLPixelFormat(forDisplayMask mask: UInt32) -> CGLPixelFormatObj {
        let candidates: [[CGLPixelFormatAttribute]] = [
            [
                kCGLPFAOpenGLProfile,
                CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
                kCGLPFAAccelerated,
                kCGLPFADoubleBuffer,
                kCGLPFAAllowOfflineRenderers,
                _CGLPixelFormatAttribute(rawValue: 0)
            ],
            [
                kCGLPFAOpenGLProfile,
                CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
                kCGLPFADoubleBuffer,
                _CGLPixelFormatAttribute(rawValue: 0)
            ]
        ]
        for attributes in candidates {
            var format: CGLPixelFormatObj?
            var count: GLint = 0
            if CGLChoosePixelFormat(attributes, &format, &count) == kCGLNoError, let format {
                return format
            }
        }
        return super.copyCGLPixelFormat(forDisplayMask: mask)
    }

    override func copyCGLContext(forPixelFormat pixelFormat: CGLPixelFormatObj) -> CGLContextObj {
        let context = super.copyCGLContext(forPixelFormat: pixelFormat)
        var swapInterval: GLint = 1
        CGLSetParameter(context, kCGLCPSwapInterval, &swapInterval)
        CGLSetCurrentContext(context)
        glContext = context
        if controller.createRenderContext() {
            controller.setUpdateCallback({ pointer in
                guard let pointer else { return }
                let layer = Unmanaged<MPVLayer>.fromOpaque(pointer).takeUnretainedValue()
                layer.markFrameReady()
            }, context: Unmanaged.passUnretained(self).toOpaque())
        }
        return context
    }

    override func canDraw(
        inCGLContext ctx: CGLContextObj,
        pixelFormat pf: CGLPixelFormatObj,
        forLayerTime t: CFTimeInterval,
        displayTime ts: UnsafePointer<CVTimeStamp>?
    ) -> Bool {
        if Self.diagnose { Self.canDrawCount += 1 }
        stateLock.lock()
        let force = forceRedraw
        let ready = frameReady
        frameReady = false
        stateLock.unlock()
        var hasFrame = false
        if ready {
            let flags = controller.renderUpdateFlags()
            hasFrame = flags & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0
            if Self.diagnose { Self.events.append("canDraw flags=\(flags) force=\(force)") }
        }
        return force || hasFrame
    }

    override func draw(
        inCGLContext ctx: CGLContextObj,
        pixelFormat pf: CGLPixelFormatObj,
        forLayerTime t: CFTimeInterval,
        displayTime ts: UnsafePointer<CVTimeStamp>?
    ) {
        stateLock.lock()
        forceRedraw = false
        stateLock.unlock()
        var framebuffer: GLint = 0
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &framebuffer)
        var viewport: [GLint] = [0, 0, 0, 0]
        glGetIntegerv(GLenum(GL_VIEWPORT), &viewport)

        if controller.renderContext == nil {
            glClearColor(0, 0, 0, 1)
            glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
        } else {
            let code = controller.render(fbo: framebuffer, width: viewport[2], height: viewport[3])
            if Self.diagnose { Self.events.append("draw fbo=\(framebuffer) size=\(viewport[2])x\(viewport[3]) code=\(code) error=\(glGetError())") }
        }
        if Self.diagnose {
            Self.drawCount += 1
            glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), GLuint(framebuffer))
            var pixel: [UInt8] = [0, 0, 0, 0]
            glReadPixels(viewport[2] / 2, viewport[3] / 2, 1, 1, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), &pixel)
            if pixel[0] > 40 || pixel[1] > 40 || pixel[2] > 40 {
                Self.coloredCount += 1
            }
        }
        glFlush()
    }

    func markFrameReady() {
        if Self.diagnose {
            Self.updateCount += 1
            Self.events.append("update")
        }
        stateLock.lock()
        frameReady = true
        stateLock.unlock()
    }

    func requestRedraw() {
        stateLock.lock()
        forceRedraw = true
        stateLock.unlock()
    }

    func teardown() {
        isAsynchronous = false
        renderQueue.sync {
            if let glContext {
                CGLLockContext(glContext)
                CGLSetCurrentContext(glContext)
                controller.freeRenderContext()
                CGLUnlockContext(glContext)
            } else {
                controller.freeRenderContext()
            }
        }
    }
}

final class MPVVideoView: NSView {
    let videoLayer: MPVLayer

    init(controller: MPVController) {
        videoLayer = MPVLayer(controller: controller)
        super.init(frame: .zero)
        layer = videoLayer
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        videoLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        videoLayer.contentsScale = window?.backingScaleFactor ?? 2
        videoLayer.requestRedraw()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        videoLayer.contentsScale = window?.backingScaleFactor ?? 2
        videoLayer.requestRedraw()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        videoLayer.requestRedraw()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

struct MPVSurface: NSViewRepresentable {
    let view: MPVVideoView

    func makeNSView(context: Context) -> MPVVideoView {
        view
    }

    func updateNSView(_ nsView: MPVVideoView, context: Context) {}
}

enum RenderSelfTest {
    static func run(file: String) -> Bool {
        let attributes: [CGLPixelFormatAttribute] = [
            kCGLPFAOpenGLProfile,
            CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
            kCGLPFAAllowOfflineRenderers,
            _CGLPixelFormatAttribute(rawValue: 0)
        ]
        var format: CGLPixelFormatObj?
        var count: GLint = 0
        guard CGLChoosePixelFormat(attributes, &format, &count) == kCGLNoError, let format else {
            print("Bildtest: kein OpenGL-Pixelformat")
            return false
        }
        var context: CGLContextObj?
        guard CGLCreateContext(format, nil, &context) == kCGLNoError, let context else {
            print("Bildtest: kein OpenGL-Kontext")
            return false
        }
        CGLSetCurrentContext(context)

        let width: GLsizei = 320
        let height: GLsizei = 240
        var framebuffer: GLuint = 0
        var texture: GLuint = 0
        glGenFramebuffers(1, &framebuffer)
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), framebuffer)
        glGenTextures(1, &texture)
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, width, height, 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), nil)
        glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_2D), texture, 0)

        guard let controller = MPVController(audio: false) else {
            print("Bildtest: mpv startet nicht")
            return false
        }
        defer {
            controller.freeRenderContext()
            controller.destroy()
        }
        guard controller.createRenderContext() else {
            print("Bildtest: Render-Kontext fehlgeschlagen: \(controller.renderError ?? "?")")
            return false
        }
        controller.command(["loadfile", file, "replace"])

        let deadline = Date().addingTimeInterval(20)
        var pixels = [UInt8](repeating: 0, count: Int(width * height * 4))
        var frames = 0
        var lastCode: Int32 = 0
        print("Bildtest: Framebuffer-Status \(glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER))), Renderer \(String(cString: glGetString(GLenum(GL_RENDERER))))")
        while Date() < deadline {
            if controller.renderUpdateFlags() & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0 {
                frames += 1
                lastCode = controller.render(fbo: Int32(framebuffer), width: width, height: height)
                glFinish()
                glBindFramebuffer(GLenum(GL_FRAMEBUFFER), framebuffer)
                glReadPixels(0, 0, width, height, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), &pixels)
                let colored = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0] > 40 || pixels[$0 + 1] > 40 || pixels[$0 + 2] > 40 }.count
                if colored > Int(width * height) / 4 {
                    print("Bildtest: Bild gerendert (\(colored) farbige Pixel)")
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        let sample = Array(pixels.prefix(16))
        print("Bildtest: kein Bild innerhalb von 20 Sekunden, Frames \(frames), letzter Code \(lastCode), Pixel \(sample), Zeit \(controller.string("time-pos") ?? "-"), Video \(controller.string("video-codec") ?? "-")")
        return false
    }
}

enum WindowSelfTest {
    @MainActor
    static func run(file: String) -> Bool {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        guard let controller = MPVController(audio: false) else {
            print("Fenstertest: mpv startet nicht")
            return false
        }
        let window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: 640, height: 360),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        let view = MPVVideoView(controller: controller)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        MPVLayer.diagnose = true
        controller.command(["loadfile", file, "replace"])

        let end = Date().addingTimeInterval(10)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        print("Fenstertest: \(MPVLayer.updateCount) neue Bilder gemeldet, \(MPVLayer.canDrawCount) Abfragen, sichtbar \(window.isVisible), Bildschirm \(window.screen?.frame.debugDescription ?? "keiner")")
        print("Fenstertest: Ablauf \(MPVLayer.events.prefix(20).joined(separator: " | "))")
        print("Fenstertest: \(MPVLayer.drawCount) Zeichenvorgänge, \(MPVLayer.coloredCount) mit Bild, Render-Kontext \(controller.renderContext != nil), Fehler \(controller.renderError ?? "-")")
        let success = MPVLayer.coloredCount > 5
        view.videoLayer.teardown()
        controller.destroy()
        return success
    }
}
