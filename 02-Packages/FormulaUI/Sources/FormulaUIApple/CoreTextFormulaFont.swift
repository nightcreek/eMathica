#if canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation

/// Bundled math typography used by the Apple Formula renderer.
public enum CoreTextFormulaFont {
    public static func xitsMath(size: CGFloat) throws -> CTFont {
        guard let url = Bundle.module.url(
            forResource: "XITSMath-Regular",
            withExtension: "otf"
        ) else {
            throw CoreTextFormulaFontError.missingBundledFont
        }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first else {
            throw CoreTextFormulaFontError.invalidFontDescriptor
        }

        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        guard CTFontCopyPostScriptName(font) as String == "XITSMath-Regular" else {
            throw CoreTextFormulaFontError.unexpectedFontIdentity
        }
        return font
    }
}

public enum CoreTextFormulaFontError: Error, Equatable {
    case missingBundledFont
    case invalidFontDescriptor
    case unexpectedFontIdentity
}
#endif
