import CoreGraphics

/// Bounded projection of Qt 6.7.3 QCosmeticStroker::drawLineAA/Dasher for the
/// raster-only fast-pen case. Qt uses dominant-axis device pixels and 26.6 /
/// 16.16 arithmetic here, not the PDF engine's geometric dash lengths.
/// Reference: qtbase/src/gui/painting/qcosmeticstroker.cpp (archived in S6).
enum DiagramRasterDash {
    struct Pixel { let x:Int;let y:Int;let coverage:Int }

    static func pixels(from a:CGPoint,to b:CGPoint,pattern:[CGFloat],opacity:CGFloat) -> [Pixel]? {
        guard [a.x,a.y,b.x,b.y,opacity].allSatisfy(\.isFinite),
              max(abs(a.x),abs(a.y),abs(b.x),abs(b.y))<2_000_000,
              pattern.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 1024 }) else { return nil }
        var x1=Int64(a.x*64),y1=Int64(a.y*64),x2=Int64(b.x*64),y2=Int64(b.y*64)
        let vertical=abs(x2-x1)<abs(y2-y1)
        if vertical { swap(&x1,&y1);swap(&x2,&y2) }
        guard abs(x2-x1)<=131_072*64 else { return nil }
        if x1 == x2 { return [] }
        let reverse=x1>x2
        if reverse { swap(&x1,&x2);swap(&y1,&y2) }
        let increment=((y2-y1)*65_536)/(x2-x1)
        var minor=(y1-32)*1024-((((x1&63)-32)*increment)>>6)
        // Each QEMultiLinePath leg is an independent square-capped subpath.
        x1-=32;minor-=increment>>1;x2+=32
        let sourcePattern=pattern.isEmpty ? [CGFloat(1),1] : pattern
        let lengths=(reverse ? Array(sourcePattern.reversed()) : sourcePattern).map { max(1,min(Int64($0*64),65_536)) }
        var cumulative:[Int64]=[],total:Int64=0
        for length in lengths { total+=length;cumulative.append(total) }
        var offset=reverse ? total-(x2-x1)-((x1&63)-32) : -((x1&63)-32)
        offset=((offset%total)+total)%total
        var dashIndex=cumulative.firstIndex(where:{offset<$0}) ?? 0
        let start=x1>>6,end=x2>>6
        let alphaStart=start == end ? x2-x1 : 64-(x1&63),alphaEnd=start == end ? 0 : x2&63
        let alpha=max(0,min(Int(opacity*256),256))
        var result:[Pixel]=[]
        for major in start...end {
            let on=pattern.isEmpty || ((dashIndex+(reverse ? 0 : 1))&1 == 1)
            let factor=major == start ? alphaStart : (major == end ? alphaEnd : 64)
            if on && factor > 0 {
                let fractional=(minor>>8)&255,whole=minor>>16
                for (position,coverage) in [(whole,((255-fractional)*factor)>>6),(whole+1,(fractional*factor)>>6)] where coverage > 0 {
                    result.append(.init(x:Int(vertical ? position : major),y:Int(vertical ? major : position),coverage:(Int(coverage)*alpha)>>8))
                }
            }
            minor+=increment;offset=(offset+64)%total
            // An adjustment can jump across a short dash and the period end.
            dashIndex=cumulative.firstIndex(where:{offset<$0}) ?? 0
        }
        return result
    }

    static func draw(from a:CGPoint,to b:CGPoint,pattern:[CGFloat],width:CGFloat,color:CGColor,in context:CGContext) -> Bool {
        let transform=context.ctm,scale=hypot(transform.a,transform.b)
        guard abs(transform.b)<0.000001,abs(transform.c)<0.000001,scale > 0,transform.d < 0 else { return false }
        let p=a.applying(transform),q=b.applying(transform)
        // Negating device y gives the same top-left pixel convention as Qt;
        // integer translations do not change fixed-point fractional coverage.
        guard let pixels=pixels(from:.init(x:p.x,y:-p.y),to:.init(x:q.x,y:-q.y),pattern:pattern,opacity:width == 0 ? 1 : width*scale) else { return false }
        let inverse=transform.inverted()
        context.saveGState();defer { context.restoreGState() }
        context.setShouldAntialias(false)
        var paths:[Int:CGMutablePath]=[:]
        for pixel in pixels where pixel.coverage > 0 {
            let path=paths[pixel.coverage] ?? CGMutablePath()
            path.addRect(CGRect(x:pixel.x,y:-pixel.y-1,width:1,height:1).applying(inverse));paths[pixel.coverage]=path
        }
        for (coverage,path) in paths {
            guard let ink=color.copy(alpha:color.alpha*CGFloat(coverage)/255) else { continue }
            context.setFillColor(ink);context.addPath(path);context.fillPath()
        }
        return true
    }
}
