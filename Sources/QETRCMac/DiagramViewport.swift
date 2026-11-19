import CoreGraphics

/// A value snapshot of scroll geometry, independent of GeometryProxy lifetime.
enum DiagramViewport {
    struct Measurement: Equatable, Sendable {
        let contentFrame: CGRect
        let viewportSize: CGSize
        var viewport: CGRect? { DiagramViewport.measured(contentFrame: contentFrame, viewportSize: viewportSize) }
    }
    static func measured(contentFrame: CGRect, viewportSize: CGSize) -> CGRect? {
        guard [contentFrame.minX, contentFrame.minY, contentFrame.width, contentFrame.height,
               viewportSize.width, viewportSize.height].allSatisfy(\.isFinite),
              contentFrame.width > 0, contentFrame.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else { return nil }
        return CGRect(x: max(-contentFrame.minX, 0), y: max(-contentFrame.minY, 0),
                      width: viewportSize.width, height: viewportSize.height)
    }
}
