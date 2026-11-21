import AppKit
import CoreText

/// A bounded shared glyph cache; keys include the complete native font
/// descriptor and drawing attributes. NSCache evicts under memory pressure.
final class DiagramTextCache: @unchecked Sendable {
    static let shared=DiagramTextCache()
    private final class Box:NSObject {let value:Any;init(_ value:Any){self.value=value}}
    private final class Key:NSObject {
        let kind:String,text:String,extra:String
        let font:NSFont
        init(kind:String,text:String,font:NSFont,extra:String) {self.kind=kind;self.text=text;self.font=font;self.extra=extra}
        override var hash:Int {var h=Hasher();h.combine(kind);h.combine(text);h.combine(extra);h.combine(font.hash);return h.finalize()}
        override func isEqual(_ object:Any?) -> Bool {
            guard let other=object as? Key else{return false}
            return kind==other.kind && text==other.text && extra==other.extra && font.isEqual(other.font)
        }
    }
    private let values=NSCache<Key,Box>()
    private let lock=NSRecursiveLock()
    init() {values.countLimit=4096;values.totalCostLimit=8*1024*1024}
    func value<T>(kind:String,text:String,font:NSFont,extra:String="",build:()->T) -> T {
        let key=Key(kind:kind,text:text,font:font,extra:extra)
        lock.lock();defer{lock.unlock()}
        if let cached=values.object(forKey:key)?.value as? T {return cached}
        let result=build();values.setObject(Box(result),forKey:key,cost:512+text.utf16.count*96);return result
    }
}
