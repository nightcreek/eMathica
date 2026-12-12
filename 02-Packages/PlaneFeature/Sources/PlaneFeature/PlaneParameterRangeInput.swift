import Foundation
import Sampling

public enum PlaneParameterRangeBound: Sendable, Equatable {
    case lower, upper

    public var label: String { self == .lower ? "Lower" : "Upper" }
}

public enum PlaneParameterRangeInputError: Error, Equatable, Sendable {
    case emptyBound(PlaneParameterRangeBound)
    case malformedBound(PlaneParameterRangeBound)
    case nonFiniteBound(PlaneParameterRangeBound)
    case unorderedBounds

    public var message: String {
        switch self {
        case .emptyBound(let bound): "Enter the \(bound.label.lowercased()) bound"
        case .malformedBound(let bound): "\(bound.label) bound: use numbers, π, + − × ÷ and ( )"
        case .nonFiniteBound(let bound): "\(bound.label) bound must be finite"
        case .unorderedBounds: "Enter finite bounds with lower < upper"
        }
    }
}

/// Parses and formats the deliberately small expression syntax used for curve parameter bounds.
public enum PlaneParameterRangeInput {
    public static func domain(lower: String, upper: String) -> Result<SamplingDomain, PlaneParameterRangeInputError> {
        switch parseBound(lower, bound: .lower) {
        case .failure(let error): return .failure(error)
        case .success(let lowerValue):
            switch parseBound(upper, bound: .upper) {
            case .failure(let error): return .failure(error)
            case .success(let upperValue):
                guard let domain = try? SamplingDomain(lowerBound: lowerValue, upperBound: upperValue) else {
                    return .failure(.unorderedBounds)
                }
                return .success(domain)
            }
        }
    }

    public static func text(for value: Double) -> String {
        if value == 0 { return "0" }
        let ratio = value / Double.pi
        for denominator in 1...12 {
            let numerator = (ratio * Double(denominator)).rounded()
            guard numerator != 0, abs(numerator) <= 24,
                  abs(value - numerator / Double(denominator) * Double.pi) <= 1e-9 else { continue }
            let magnitude = Int(abs(numerator))
            let coefficient = magnitude == 1 ? "" : String(magnitude)
            let sign = numerator < 0 ? "−" : ""
            return denominator == 1 ? "\(sign)\(coefficient)π" : "\(sign)\(coefficient)π/\(denominator)"
        }
        return String(format: "%.10g", locale: Locale(identifier: "en_US_POSIX"), value).replacingOccurrences(of: "-", with: "−")
    }

    private static func parseBound(_ text: String, bound: PlaneParameterRangeBound) -> Result<Double, PlaneParameterRangeInputError> {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.emptyBound(bound)) }
        do {
            var parser = RangeParser(text)
            let value = try parser.parse()
            guard value.isFinite else { return .failure(.nonFiniteBound(bound)) }
            return .success(value)
        } catch RangeParser.Failure.nonFinite {
            return .failure(.nonFiniteBound(bound))
        } catch {
            return .failure(.malformedBound(bound))
        }
    }
}

private struct RangeParser {
    enum Failure: Error { case malformed, nonFinite }
    private let characters: [Character]
    private var index = 0

    init(_ text: String) {
        characters = text.filter { !$0.isWhitespace }
    }

    mutating func parse() throws -> Double {
        let value = try additive()
        guard index == characters.count else { throw Failure.malformed }
        return value
    }

    private mutating func additive() throws -> Double {
        var value = try multiplicative()
        while let op = peek, op == "+" || op == "−" || op == "-" {
            index += 1
            let rhs = try multiplicative()
            value = try finite(op == "+" ? value + rhs : value - rhs)
        }
        return value
    }

    private mutating func multiplicative() throws -> Double {
        var value = try unary()
        while let op = peek {
            if op == "*" || op == "×" || op == "/" || op == "÷" {
                index += 1
                let rhs = try unary()
                if op == "/" || op == "÷", rhs == 0 { throw Failure.nonFinite }
                value = try finite(op == "/" || op == "÷" ? value / rhs : value * rhs)
            } else if beginsFactor(op) {
                value = try finite(value * (try unary()))
            } else {
                break
            }
        }
        return value
    }

    private mutating func unary() throws -> Double {
        if peek == "+" { index += 1; return try unary() }
        if peek == "−" || peek == "-" { index += 1; return try finite(-(try unary())) }
        return try primary()
    }

    private mutating func primary() throws -> Double {
        guard let char = peek else { throw Failure.malformed }
        if char == "(" {
            index += 1
            let value = try additive()
            guard peek == ")" else { throw Failure.malformed }
            index += 1
            return value
        }
        if char == "π" { index += 1; return .pi }
        if char == "p", index + 1 < characters.count, characters[index + 1] == "i" {
            index += 2
            return .pi
        }
        if char.isNumber || char == "." { return try number() }
        throw Failure.malformed
    }

    private mutating func number() throws -> Double {
        let start = index
        var sawDigit = false
        var sawPoint = false
        while let char = peek {
            if char.isASCII && char.isNumber { sawDigit = true; index += 1 }
            else if char == ".", !sawPoint { sawPoint = true; index += 1 }
            else { break }
        }
        guard sawDigit, let value = Double(String(characters[start..<index])) else { throw Failure.malformed }
        return try finite(value)
    }

    private func beginsFactor(_ char: Character) -> Bool {
        char == "(" || char == "π" || char == "p" || char == "." || (char.isASCII && char.isNumber)
    }

    private var peek: Character? { index < characters.count ? characters[index] : nil }

    private func finite(_ value: Double) throws -> Double {
        guard value.isFinite else { throw Failure.nonFinite }
        return value
    }
}
