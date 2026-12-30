import MetalKit
import SwiftUI

/// The moving liquid behind Cadence's windows, the same as site/liquid.js draws on the
/// web. It exists only while a window is open, and moves only while that window is in
/// use and the person has not asked for less motion.
struct LiquidMetal: View {
    /// Parts of the view, from 0 to 1 in both directions, that stay black for text.
    let calm: [CGRect]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        MetalSurface(calm: calm, isMoving: !reduceMotion && activeState != .inactive)
            .background(Brand.ink)
            .accessibilityHidden(true)
    }
}

private struct MetalSurface: NSViewRepresentable {
    let calm: [CGRect]
    let isMoving: Bool

    func makeCoordinator() -> LiquidRenderer? { LiquidRenderer() }

    func makeNSView(context: Context) -> NSView {
        // Without Metal the black background behind this view is all there is.
        guard let renderer = context.coordinator else { return NSView() }
        let view = PassthroughMetalView(frame: .zero, device: renderer.device)
        view.delegate = renderer
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.enableSetNeedsDisplay = false
        // The picture is soft, so one pixel per point looks the same and saves power.
        view.autoResizeDrawable = false
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let view = view as? MTKView, let renderer = context.coordinator else { return }
        renderer.calm = calm
        renderer.isMoving = isMoving
        view.enableSetNeedsDisplay = !isMoving
        view.isPaused = !isMoving
        view.needsDisplay = true
    }
}

/// Clicks belong to what lies on top or to the window behind.
private final class PassthroughMetalView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var mouseDownCanMoveWindow: Bool { true }

    override func layout() {
        super.layout()
        drawableSize = CGSize(width: max(1, bounds.width), height: max(1, bounds.height))
        needsDisplay = true
    }
}

@MainActor
private final class LiquidRenderer: NSObject, MTKViewDelegate {
    /// In the order the shader reads them.
    private struct Inputs {
        var size: SIMD2<Float>
        var time: Float
        var padding: Float = 0
        var calm: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    }

    let device: any MTLDevice
    var calm: [CGRect] = []
    var isMoving = false
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    /// A moment with colour on both sides.
    private var time: Float = 58
    private var lastFrame: CFTimeInterval?

    init?(source: String = LiquidMetalShader.source) {
        // Compiled when a window opens. Building it beforehand would need Xcode.
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
            let library = try? device.makeLibrary(source: source, options: nil)
        else { return nil }
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "corners")
        description.fragmentFunction = library.makeFunction(name: "liquid")
        description.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: description) else {
            return nil
        }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if isMoving, let lastFrame { time += Float(min(0.1, now - lastFrame)) * 0.8 }
        lastFrame = isMoving ? now : nil

        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
            let commands = queue.makeCommandBuffer(),
            let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        let size = SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height))
        var inputs = Inputs(size: size, time: time, calm: (box(0, size), box(1, size), box(2, size)))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&inputs, length: MemoryLayout<Inputs>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    /// Left, top, right and bottom in pixels. Unused boxes sit far outside the picture.
    private func box(_ index: Int, _ size: SIMD2<Float>) -> SIMD4<Float> {
        guard calm.indices.contains(index) else { return SIMD4(repeating: -1e5) }
        let box = calm[index]
        return SIMD4(
            Float(box.minX) * size.x, Float(box.minY) * size.y, Float(box.maxX) * size.x,
            Float(box.maxY) * size.y)
    }
}
