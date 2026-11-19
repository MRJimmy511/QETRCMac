import AppKit

/// A bounded, immutable scene capture shared by all output adapters. The scale
/// is raster density only; PDF/print MediaBox always remains in logical points.
@MainActor final class DiagramDrawing {
    let renderer: DiagramRenderer
    let crop: CGRect
    var scale:CGFloat = 2
    var size:CGSize { crop.size }

    init?(renderer:DiagramRenderer,viewport:CGRect? = nil) {
        let scene=renderer.makeScene(),page=CGRect(x:0,y:0,width:scene.size.width*renderer.scale,height:scene.size.height*renderer.scale)
        guard scene.diagnostics.isEmpty,[page.width,page.height].allSatisfy(\.isFinite),
              page.width > 0,page.height > 0,page.width <= 32_768,page.height <= 32_768 else { return nil }
        let crop=viewport.map { $0.intersection(page) } ?? page
        guard !crop.isNull,crop.width > 0,crop.height > 0,
              [crop.minX,crop.minY,crop.width,crop.height].allSatisfy(\.isFinite) else { return nil }
        self.renderer=renderer;self.crop=crop
    }

    func draw(in context:CGContext,target:DiagramCGPainter.Target = .vector) {
        context.saveGState();defer { context.restoreGState() }
        context.translateBy(x:0,y:size.height);context.scaleBy(x:1,y:-1)
        context.clip(to:.init(origin:.zero,size:size))
        context.translateBy(x:-crop.minX,y:-crop.minY)
        context.scaleBy(x:renderer.scale,y:renderer.scale)
        DiagramCGPainter(renderer:renderer,target:target).draw(in:context)
    }

    func render(_ callback:(CGSize,(CGContext)->Void)->Void) { callback(size,{ draw(in:$0) }) }

    var cgImage:CGImage? {
        guard scale.isFinite,scale > 0,scale <= 4,
              size.width*size.height*scale*scale <= 128_000_000,
              let space=CGColorSpace(name:CGColorSpace.sRGB),
              let context=CGContext(data:nil,width:Int(ceil(size.width*scale)),height:Int(ceil(size.height*scale)),
                  bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x:scale,y:scale);draw(in:context,target:.raster)
        return context.makeImage()
    }
}
