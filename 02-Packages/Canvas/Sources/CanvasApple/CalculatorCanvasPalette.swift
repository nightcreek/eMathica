#if canImport(AppKit)
import AppKit

/// One default drawing surface for the Plane and Space calculators.
public enum CalculatorCanvasPalette {
    public static func background(isDark: Bool) -> NSColor {
        isDark ? NSColor(srgbRed: 0.055, green: 0.075, blue: 0.11, alpha: 1) : .white
    }
}
#endif
