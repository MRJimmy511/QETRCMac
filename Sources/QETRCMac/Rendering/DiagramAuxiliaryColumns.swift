import AppKit

enum DiagramAuxiliaryColumns {
    static func numericFont(_ font:NSFont) -> NSFont {
        let traits=NSFontManager.shared.traits(of:font)
        return .monospacedDigitSystemFont(ofSize:font.pointSize,weight:traits.contains(.boldFontMask) ? .bold : .regular)
    }
    static let padding:CGFloat=6
    static func width(header:String,values:[String],font:NSFont,minimum:CGFloat) -> CGFloat {
        ceil(max(minimum,([header]+values).map {DiagramTypography.measure($0,font:font).width+2*padding}.max() ?? minimum))
    }
}
