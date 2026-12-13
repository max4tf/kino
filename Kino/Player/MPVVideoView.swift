import AppKit
import OpenGL.GL3
import QuartzCore
import SwiftUI

final class MPVLayer: CAOpenGLLayer {
    let controller: MPVController
    private let renderQueue = DispatchQueue(label: "de.elou.kino.mpv.render")
    private var glContext: CGLContextObj?

    init(controller: MPVController) {
        self.controller = controller
        super.init()
        isAsynchronous = false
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
                layer.requestRender()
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
        true
    }

    override func draw(
        inCGLContext ctx: CGLContextObj,
        pixelFormat pf: CGLPixelFormatObj,
        forLayerTime t: CFTimeInterval,
        displayTime ts: UnsafePointer<CVTimeStamp>?
    ) {
        var framebuffer: GLint = 0
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &framebuffer)
        var viewport: [GLint] = [0, 0, 0, 0]
        glGetIntegerv(GLenum(GL_VIEWPORT), &viewport)

        if controller.renderContext == nil {
            glClearColor(0, 0, 0, 1)
            glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
        } else {
            controller.render(fbo: framebuffer, width: viewport[2], height: viewport[3])
        }
        glFlush()
    }

    override func display() {
        super.display()
        CATransaction.flush()
    }

    func requestRender() {
        renderQueue.async { [weak self] in
            self?.display()
        }
    }

    func teardown() {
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
        videoLayer.setNeedsDisplay()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        videoLayer.contentsScale = window?.backingScaleFactor ?? 2
        videoLayer.setNeedsDisplay()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        videoLayer.setNeedsDisplay()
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
