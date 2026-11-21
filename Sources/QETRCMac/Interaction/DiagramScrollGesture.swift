import AppKit

struct DiagramScrollGesture {
    enum Route:Equatable {case native,horizontal,vertical,panHorizontal,ignore}
    private var route:Route?
    private var lastTime:TimeInterval = -.infinity
    mutating func routing(flags:NSEvent.ModifierFlags,phase:NSEvent.Phase,momentum:NSEvent.Phase,time:TimeInterval) -> Route {
        if !momentum.isEmpty {
            let result:Route=(route == .horizontal || route == .vertical) ? .ignore:(route == .panHorizontal ? .panHorizontal:.native)
            if momentum.contains(.ended) || momentum.contains(.cancelled) {route=nil}
            return result
        }
        if phase.contains(.began) || route == nil || (phase.isEmpty && time-lastTime>0.15) {
            let f=flags.intersection([.command,.option,.control,.shift])
            route=f == .command ? .horizontal:(f == .option ? .vertical:(f == .shift ? .panHorizontal:.native))
        }
        lastTime=time
        let result=route ?? .native
        // Retain the mode until momentum ends or a new gesture begins.
        if phase.contains(.cancelled) {route=nil}
        return result
    }
}
