import Foundation

enum DiagramViewportAction {
    case zoom(DiagramViewTransform.Axis,CGFloat)
    case setScale(DiagramViewTransform.Axis,CGFloat)
    case fit,reset,resetX,resetY,focus
    case revealTrain(UUID)
}
struct DiagramViewportRequest {
    let id=UUID()
    let action:DiagramViewportAction
}
