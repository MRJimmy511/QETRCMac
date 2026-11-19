import CoreGraphics

/// A value snapshot of scroll geometry, independent of GeometryProxy lifetime.
enum DiagramViewport {
    static func measured(contentFrame: CGRect, viewportSize: CGSize) -> CGRect? {
        CGRect(x: max(-contentFrame.minX, 0), y: max(-contentFrame.minY, 0),
               width: viewportSize.width, height: viewportSize.height)
    }
}
