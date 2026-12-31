import Foundation

/// All values are integer seconds, on one expanded axis.
struct FourClockEnvelope:Hashable, Sendable {
    let fromStart:Int64, fromEnd:Int64, toStart:Int64, toEnd:Int64, period:Int64
    init?(fromStart:Int64, fromEnd:Int64, toStart:Int64, toEnd:Int64, period:Int64) {
        guard period>0,period<=259200,(0..<period).contains(fromStart),
              (-period..<(2*period)).contains(fromEnd),(-period..<(2*period)).contains(toStart),(-period..<(2*period)).contains(toEnd),
              fromStart<=fromEnd,toStart<=toEnd,
              max(fromEnd,toEnd)-min(fromStart,toStart)<period else{return nil}
        self.fromStart=fromStart;self.fromEnd=fromEnd;self.toStart=toStart;self.toEnd=toEnd;self.period=period
    }
    static func modulo(_ value:Int64,_ p:Int64)->Int64 {let r=value%p;return r<0 ? r+p:r}
    static func floorDiv(_ x:Int64,_ p:Int64)->Int64 {let q=x/p,r=x%p;return r<0 ? q-1:q}
    /// Four clock faces plus explicit destination-start cycle lift; if absent,
    /// nearest signed cyclic displacement is a display/editor default ONLY.
    static func manual(_ fs:Int64,_ fe:Int64,_ ts:Int64,_ te:Int64,period p:Int64,toStartCycle:Int64?=nil)->Self? {
        guard p>0,p<=259200,[fs,fe,ts,te].allSatisfy({(0..<p).contains($0)}),toStartCycle.map({(-1...1).contains($0)}) ?? true else{return nil}
        let start:Int64
        if let cycle=toStartCycle {start=ts+cycle*p}
        else {let d=modulo(ts-fs,p);guard 2*d != p else{return nil};start=fs+(2*d>p ? d-p:d)}
        return .init(fromStart:fs,fromEnd:fs+modulo(fe-fs,p),toStart:start,toEnd:start+modulo(te-ts,p),period:p)
    }
    func reversed()->Self? {
        let normalized=Self.modulo(toStart,period),shift=normalized-toStart
        return .init(fromStart:normalized,fromEnd:toEnd+shift,toStart:fromStart+shift,toEnd:fromEnd+shift,period:period)
    }
    var empty:Bool {fromStart==fromEnd && toStart==toEnd}
    var rectangular:Bool {fromStart==toStart && fromEnd==toEnd}
    /// Both selected edge trains are legal. Exact integral displacement band
    /// over the strict spatial and temporal interior, BEFORE periodic copies.
    /// All four envelope values share one expanded cycle; train clocks may be
    /// wrapped or expanded. The lower and upper differences are affine, so
    /// their union over the interior is a single open interval.
    static func shiftBand(fromStart:Int64,fromEnd:Int64,toStart:Int64,toEnd:Int64,
                          departure:Int64,arrival:Int64,period:Int64)->ClosedRange<Int64>? {
        guard period>0,(fromStart<fromEnd || toStart<toEnd) else{return nil}
        let a=modulo(departure,period)
        let duration=arrival>=departure ? arrival-departure:arrival-departure+period
        guard duration>0,duration<=period else{return nil}
        let b=a+duration
        let lo=min(fromStart-a,toStart-b)+1,hi=max(fromEnd-a,toEnd-b)-1
        return lo<=hi ? lo...hi:nil
    }
    static func exitShift(band:ClosedRange<Int64>,period:Int64,forward:Bool)->Int64? {
        let first = -floorDiv(band.upperBound,period)
        let last = floorDiv(-band.lowerBound,period)
        guard first<=last else{return nil}
        if band.upperBound-band.lowerBound+1>=period {return forward ? period:-period}
        return forward ? band.upperBound+last*period+1:band.lowerBound+first*period-1
    }
    func shiftedBand(trainStart a:Int64,trainEnd b:Int64,reversed:Bool=false)->ClosedRange<Int64>? {
        Self.shiftBand(fromStart:reversed ? toStart:fromStart,fromEnd:reversed ? toEnd:fromEnd,
                       toStart:reversed ? fromStart:toStart,toEnd:reversed ? fromEnd:toEnd,
                       departure:a,arrival:b,period:period)
    }
    func conflicts(trainStart a:Int64,trainEnd b:Int64,reversed:Bool=false)->Bool {
        guard let band=shiftedBand(trainStart:a,trainEnd:b,reversed:reversed) else{return false}
        return Self.exitShift(band:band,period:period,forward:true) != nil
    }
    /// Conservative Qt minute-envelope projection. Empty/whole graph cases
    /// require explicit export rejection (Qt equal times mean empty).
    var conservativeQt:(begin:Int64,end:Int64)? {
        guard !empty else{return (0,0)}
        let l=Self.floorDiv(min(fromStart,toStart),60)*60
        let u=(-Self.floorDiv(-max(fromEnd,toEnd),60))*60
        guard u-l<period else{return nil}
        return (Self.modulo(l,period),Self.modulo(u,period))
    }
}

