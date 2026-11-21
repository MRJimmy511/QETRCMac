import AppKit
import CoreText

/// Resolved presentation fonts. Raw Qt font strings remain in codec provenance;
/// this projection never writes a fallback font into the source file.
struct DiagramTypography {
    struct Glyphs {
        let font:CTFont
        let glyphs:[CGGlyph]
        let positions:[CGPoint]
    }
    struct CompressedLayout {
        let runs:[Glyphs]
        let size:CGSize
        let ascent:CGFloat
    }
    let train: NSFont
    let station: NSFont
    let time: NSFont
    let substitutions: [String]

    init(config:[String:Any] = [:]) {
        var substitutions: [String] = []
        func resolve(_ key:String) -> NSFont {
            guard let raw=config[key] as? String else { return .systemFont(ofSize:key == "time_font" ? 24 : 12) }
            let parts=raw.split(separator:",",omittingEmptySubsequences:false).map(String.init)
            let family=parts.first ?? ""
            let pointSize=parts.count > 1 ? Double(parts[1]) ?? 9 : 9
            let pixelSize=parts.count > 2 ? Double(parts[2]) ?? -1 : -1
            // QGraphics coordinates use Qt's 96-DPI font scale. Explicit pixel
            // size takes precedence over the serialized point size.
            let size=pixelSize > 0 ? pixelSize : (pointSize*96/72).rounded()
            guard size.isFinite,size > 0,size <= 256 else {
                substitutions.append("\(key): 无效字体尺寸");return .systemFont(ofSize:12)
            }
            let font=NSFont(name:family,size:size) ?? NSFontManager.shared.availableMembers(ofFontFamily:family)?.first
                .flatMap { $0.first as? String }.flatMap { NSFont(name:$0,size:size) }
            var result=font ?? .systemFont(ofSize:size)
            if font == nil && !["Sans Serif","", ".AppleSystemUIFont"].contains(family) { substitutions.append("\(key): \(family) → 系统字体") }
            if parts.count > 4,let parsedWeight=Int(parts[4]) {
                // Untrusted strings must never reach subtraction/abs with an
                // Int.min/max value. This is a reported safety fallback, not
                // an attempt to reproduce Qt's malformed-font behavior.
                let rawWeight:Int
                if (0...1000).contains(parsedWeight) { rawWeight=parsedWeight }
                else { rawWeight=parts.count >= 16 ? 400 : 50;substitutions.append("\(key): 无效字重，使用常规字重") }
                let legacy=[(0,100),(12,200),(25,300),(50,400),(57,500),(63,600),(75,700),(81,800),(87,900)]
                let weight=parts.count >= 16 ? rawWeight : legacy.min { abs($0.0-rawWeight)<abs($1.0-rawWeight) }!.1
                let weights:[(Int,NSFont.Weight)]=[(100,.ultraLight),(200,.thin),(300,.light),(400,.regular),(500,.medium),(600,.semibold),(700,.bold),(800,.heavy),(900,.black)]
                let native=weights.min { abs($0.0-weight)<abs($1.0-weight) }!.1
                if font == nil { result = .systemFont(ofSize:size,weight:native) }
                else if let weighted=NSFont(descriptor:result.fontDescriptor.addingAttributes([.traits:[NSFontDescriptor.TraitKey.weight:native.rawValue]]),size:size) { result=weighted }
            }
            if parts.count > 5,parts[5] == "1" { result=NSFontManager.shared.convert(result,toHaveTrait:.italicFontMask) }
            return result
        }
        train=resolve("train_font");station=resolve("rail_font");time=resolve("time_font")
        self.substitutions=substitutions
    }
    static func effective(page:DiagramPage) -> Self {
        .init(config:effectiveConfig(page:page))
    }
    static func effectiveConfig(page:DiagramPage) -> [String:Any] {
        page.configSource?.inheritedConfig ?? (page.preservedPayload["config"] as? [String:Any] ?? [:])
    }
    static func measure(_ text:String,font:NSFont) -> CGSize {
        DiagramTextCache.shared.value(kind:"measure",text:text,font:font) { measureUncached(text,font:font) }
    }
    private static func measureUncached(_ text:String,font:NSFont) -> CGSize {
        let line=CTLineCreateWithAttributedString(attributed(text,font:font))
        var ascent:CGFloat=0,descent:CGFloat=0,leading:CGFloat=0
        let width=CTLineGetTypographicBounds(line,&ascent,&descent,&leading)
        // QFixed::fromReal truncates each positive metric to 1/64 point.
        return .init(width:width,height:ceil(floor(ascent*64)/64+floor(descent*64)/64))
    }
    /// Mirrors Qt's CoreText stretch path: match the condensed face first,
    /// apply the remaining font matrix, then QFixed advances. In Qt 6.7.3
    /// loadAdvancesForGlyphs also multiplies the matrix-derived advance by the
    /// remaining stretch. A single CGContext scale is therefore not equivalent.
    static func compressed(_ text:String,font:NSFont,stretch:CGFloat) -> CompressedLayout {
        DiagramTextCache.shared.value(kind:"compressed",text:text,font:font,extra:String(describing:stretch)) { compressedUncached(text,font:font,stretch:stretch) }
    }
    private static func compressedUncached(_ text:String,font:NSFont,stretch:CGFloat) -> CompressedLayout {
        let requested=max(min(stretch,1),0.01)
        let matched=requested < 0.875 ? NSFontManager.shared.convert(font,toHaveTrait:.condensedFontMask) : font
        let line=CTLineCreateWithAttributedString(attributed(text,font:matched))
        var runs:[Glyphs]=[],x:CGFloat=0,ascent:CGFloat=0,descent:CGFloat=0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let source=(CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            let naturalStretch:CGFloat=CTFontGetSymbolicTraits(source).contains(.traitCondensed) ? 0.75 : 1
            let ratio=requested/naturalStretch
            var matrix=CGAffineTransform(scaleX:ratio,y:1)
            let transformed=CTFontCreateWithGraphicsFont(CTFontCopyGraphicsFont(source,nil),CTFontGetSize(source),&matrix,nil)
            let count=CTRunGetGlyphCount(run)
            var glyphs=[CGGlyph](repeating:0,count:count),advances=[CGSize](repeating:.zero,count:count)
            CTRunGetGlyphs(run,CFRange(location:0,length:0),&glyphs)
            CTFontGetAdvancesForGlyphs(transformed,.horizontal,glyphs,&advances,count)
            var positions:[CGPoint]=[]
            for advance in advances {
                positions.append(.init(x:x,y:0))
                x += floor(advance.width*ratio*64)/64
            }
            runs.append(.init(font:transformed,glyphs:glyphs,positions:positions))
            ascent=max(ascent,CTFontGetAscent(transformed));descent=max(descent,CTFontGetDescent(transformed))
        }
        return .init(runs:runs,size:.init(width:x,height:ceil(floor(ascent*64)/64+floor(descent*64)/64)),ascent:ascent)
    }
    /// Qt resolves fallback *families*, whereas AppKit's implicit system-font
    /// fallback can choose UI-specific faces with different CJK line metrics.
    /// Resolve the corresponding public family before both measuring/drawing.
    /// This changes only derived typography, never the serialized font string.
    static func attributed(_ text:String,font:NSFont,color:NSColor? = nil,kern:CGFloat = 0) -> NSAttributedString {
        var attributes:[NSAttributedString.Key:Any]=[.font:font,.kern:kern]
        if let color { attributes[.foregroundColor]=color }
        let value=NSMutableAttributedString(string:text,attributes:attributes)
        let line=CTLineCreateWithAttributedString(value)
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attrs=CTRunGetAttributes(run) as NSDictionary
            guard let fallback=attrs[kCTFontAttributeName] as? NSFont,
                  fallback.fontName != font.fontName else { continue }
            let family=String(CTFontCopyFamilyName(fallback))
                .trimmingCharacters(in:CharacterSet(charactersIn:"."))
                .replacingOccurrences(of:" UI ",with:" ")
            if let resolved=NSFont(name:family,size:font.pointSize) {
                let range=CTRunGetStringRange(run)
                value.addAttribute(.font,value:resolved,range:NSRange(location:range.location,length:range.length))
            }
        }
        return value
    }
}
