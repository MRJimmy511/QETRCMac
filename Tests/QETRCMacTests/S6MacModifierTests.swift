import AppKit
import Testing
@testable import QETRCMac

@Test func s6MacCommandMapsToFrozenQtLogicalControl() {
    // qETRC DiagramWidget uses Qt::ControlModifier, not physical macOS Ctrl.
    // Qt6.7.3 QAppleKeyMapper defaults to Command->Control (no app override).
    let cases:[(NSEvent.ModifierFlags,DiagramScene.Point.Kind,DiagramDragIntent.Scope)] = [
        ([],.pass,.point),(.command,.arrival,.point),(.option,.departure,.point),
        ([.command,.option],.arrival,.point),(.shift,.pass,.forward),
        ([.command,.shift],.pass,.backward),([.option,.shift],.departure,.forward),
        ([.command,.option,.shift],.arrival,.backward),(.control,.pass,.point),
        ([.control,.shift],.pass,.forward)]
    for (flags,point,scope) in cases {
        let result=DiagramDragModifiers.selection(point:.pass,flags:flags)
        #expect(result.point == point)
        #expect(result.scope == scope)
    }
    for flags:NSEvent.ModifierFlags in [[],.command,.option,.shift,[.command,.shift]] {
        #expect(DiagramDragModifiers.selection(point:.arrival,flags:flags).point == .arrival)
        #expect(DiagramDragModifiers.selection(point:.departure,flags:flags).point == .departure)
    }
}
