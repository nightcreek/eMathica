import PlaneFeature
import Testing

@Test func parsesParameterRangeExpressions() throws {
    let examples: [(String, String, Double, Double)] = [
        ("0", "2π", 0, 2 * .pi), ("0", "2pi", 0, 2 * .pi),
        ("−π/2", "π/2", -.pi / 2, .pi / 2), ("2*π", "4π", 2 * .pi, 4 * .pi),
        ("(0)", "(π/2)", 0, .pi / 2), (" 0 \n", " 2 π ", 0, 2 * .pi),
    ]
    for (lower, upper, expectedLower, expectedUpper) in examples {
        guard case .success(let domain) = PlaneParameterRangeInput.domain(lower: lower, upper: upper) else {
            Issue.record("Expected a domain for [\(lower), \(upper)]")
            continue
        }
        #expect(abs(domain.lowerBound - expectedLower) < 1e-12)
        #expect(abs(domain.upperBound - expectedUpper) < 1e-12)
    }
    #expect(PlaneParameterRangeInput.domain(lower: "−π", upper: "2(π)").map { $0.upperBound } == .success(2 * .pi))
    #expect(PlaneParameterRangeInput.domain(lower: "+0", upper: "π2").map { $0.upperBound } == .success(2 * .pi))
    #expect(PlaneParameterRangeInput.domain(lower: "1×2", upper: "3÷1").map { $0.lowerBound } == .success(2))
    #expect(PlaneParameterRangeInput.domain(lower: "1*2", upper: "3 / 1").map { $0.upperBound } == .success(3))
    #expect(PlaneParameterRangeInput.domain(lower: "-π", upper: "π").map { $0.lowerBound } == .success(-Double.pi))
}

@Test func formatsParameterRangeExpressions() {
    #expect(PlaneParameterRangeInput.text(for: 2 * .pi) == "2π")
    #expect(PlaneParameterRangeInput.text(for: .pi / 2) == "π/2")
    #expect(PlaneParameterRangeInput.text(for: -.pi) == "−π")
    #expect(PlaneParameterRangeInput.text(for: 3 * .pi / 2) == "3π/2")
    #expect(PlaneParameterRangeInput.text(for: 0) == "0")
    #expect(PlaneParameterRangeInput.text(for: 0.0000000001) != "0")
    #expect(PlaneParameterRangeInput.text(for: 1) == "1")
    #expect(PlaneParameterRangeInput.text(for: 0.5) == "0.5")
    for value in [Double.pi, -Double.pi, Double.pi / 2, 3 * Double.pi / 2, 2 * Double.pi] {
        let formatted = PlaneParameterRangeInput.text(for: value)
        let parsed: Double
        if value < 0 {
            guard case .success(let domain) = PlaneParameterRangeInput.domain(lower: formatted, upper: "0") else {
                Issue.record("Formatted value did not parse")
                continue
            }
            parsed = domain.lowerBound
        } else {
            guard case .success(let domain) = PlaneParameterRangeInput.domain(lower: "0", upper: formatted) else {
                Issue.record("Formatted value did not parse")
                continue
            }
            parsed = domain.upperBound
        }
        #expect(abs(parsed - value) < 1e-9)
    }
}

@Test func reportsBoundSpecificErrorsAndNeverReturnsInvalidDomain() {
    #expect(PlaneParameterRangeInput.domain(lower: "", upper: "2π") == .failure(.emptyBound(.lower)))
    #expect(PlaneParameterRangeInput.domain(lower: "0", upper: "abc") == .failure(.malformedBound(.upper)))
    #expect(PlaneParameterRangeInput.domain(lower: "0", upper: "π+") == .failure(.malformedBound(.upper)))
    #expect(PlaneParameterRangeInput.domain(lower: "0", upper: "1/0") == .failure(.nonFiniteBound(.upper)))
    let unordered = PlaneParameterRangeInput.domain(lower: "4", upper: "1")
    #expect(unordered == .failure(.unorderedBounds))
    if case .failure(let error) = unordered {
        #expect(error.message == "Enter finite bounds with lower < upper")
    } else {
        Issue.record("Invalid interval unexpectedly produced a domain")
    }
}
