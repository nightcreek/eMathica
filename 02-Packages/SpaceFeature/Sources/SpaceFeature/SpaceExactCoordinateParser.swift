import Foundation
import Geometry
import MathSemantics

public enum SpaceExactCoordinateParser {
    public enum ParseError: Error, Equatable, Sendable, CustomStringConvertible {
        case invalidDecimal(String)
        case numberOutOfRange(String)

        public var description: String {
            switch self {
            case .invalidDecimal(let source): "Enter an exact decimal or rational coordinate, for example -1.25 or 5/4 (got ‘\(source)’)."
            case .numberOutOfRange(let source): "Coordinate is outside the supported exact range (‘\(source)’)."
            }
        }
    }

    /// Parses a finite base-10 integer or decimal as an exact rational value.
    /// Exponents, constants, expressions, and binary floating-point conversion are not accepted.
    public static func parse(_ source: String) throws -> ExactNumber {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ParseError.invalidDecimal(source) }
        let rationalParts = text.split(separator: "/", omittingEmptySubsequences: false)
        if rationalParts.count > 1 {
            guard rationalParts.count == 2,
                  let numerator = parseInteger(String(rationalParts[0]), allowsSign: true),
                  let denominator = parseInteger(String(rationalParts[1]), allowsSign: false) else {
                throw ParseError.invalidDecimal(source)
            }
            do {
                return try ExactNumber(numerator: numerator, denominator: denominator)
            } catch {
                throw ParseError.numberOutOfRange(source)
            }
        }
        let isNegative = text.first == "-"
        let magnitude = (text.first == "-" || text.first == "+") ? String(text.dropFirst()) : text
        let parts = magnitude.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw ParseError.invalidDecimal(source)
        }
        do {
            let value = try ExactNumber(decimalLexeme: magnitude)
            guard isNegative else { return value }
            guard value.numerator != .min,
                  let negative = try? ExactNumber(numerator: -value.numerator, denominator: value.denominator) else {
                throw ParseError.numberOutOfRange(source)
            }
            return negative
        } catch let error as ParseError {
            throw error
        } catch {
            throw ParseError.numberOutOfRange(source)
        }
    }

    private static func parseInteger(_ text: String, allowsSign: Bool) -> Int64? {
        let digits = allowsSign && (text.first == "-" || text.first == "+")
            ? String(text.dropFirst())
            : text
        guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int64(text)
    }

    public static func makePoint<Key: Hashable & Codable & Sendable>(
        id: Key,
        label: String,
        space: SpatialSpace<Key>,
        x: String,
        y: String,
        z: String
    ) throws -> GeometrySpatialPoint<Key> {
        GeometrySpatialPoint(
            id: id,
            label: label,
            definition: SpatialFreePointDefinition(
                space: SpatialSpaceReference(space.id),
                x: try parse(x),
                y: try parse(y),
                z: try parse(z)
            )
        )
    }
}
