import Foundation

/// Small deterministic starter set. These are finite Fourier approximations,
/// so their highest harmonic still goes through the regular Nyquist check.
public enum AudioTimbrePresets {
    public static let builtIn: [AudioTimbre] = {
        let sine = try! AudioTimbre(
            name: "Sine",
            series: FourierSeries(harmonics: [FourierHarmonic(order: 1, cosine: 1, sine: 0)]),
            origin: .builtInPreset
        )
        let square = try! AudioTimbre(
            name: "Square (15 harmonics)",
            series: FourierSeries(harmonics: try! stride(from: 1, through: 15, by: 2).map { order in
                try FourierHarmonic(order: order, cosine: 0, sine: 4 / .pi / Double(order))
            }),
            origin: .builtInPreset
        )
        let triangle = try! AudioTimbre(
            name: "Triangle (15 harmonics)",
            series: FourierSeries(harmonics: try! stride(from: 1, through: 15, by: 2).map { order in
                let sign = ((order - 1) / 2).isMultiple(of: 2) ? 1.0 : -1.0
                let k = Double(order)
                return try FourierHarmonic(order: order, cosine: sign * 8 / (.pi * .pi * k * k), sine: 0)
            }),
            origin: .builtInPreset
        )
        return [sine, square, triangle]
    }()
}
