import Geometry
import MathSemantics

/// The coordinate plane held fixed while the other two coordinates are moved.
public enum SpatialPointMoveConstraint: String, CaseIterable, Equatable, Hashable, Sendable {
    case xy
    case xz
    case yz

    public var title: String {
        switch self {
        case .xy: "XY plane · keep z fixed"
        case .xz: "XZ plane · keep y fixed"
        case .yz: "YZ plane · keep x fixed"
        }
    }
}

/// The exact decimal candidate produced from one approximate ray-plane hit.
public struct SpatialPointMoveQuantization: Equatable, Sendable {
    public let x: ExactNumber
    public let y: ExactNumber
    public let z: ExactNumber
    public let maximumCoordinateSnapError: Double

    public static let decimalPlaces = 6
    /// Half of one decimal step; the snap bound excludes ray-solver arithmetic error.
    public static let maximumSnapError = 0.0000005

    fileprivate init(x: ExactNumber, y: ExactNumber, z: ExactNumber, maximumCoordinateSnapError: Double) {
        self.x = x
        self.y = y
        self.z = z
        self.maximumCoordinateSnapError = maximumCoordinateSnapError
    }
}

public enum SpatialPointMoveQuantizationError: Error, Equatable, Sendable {
    case coordinateOutOfRange
}

/// Converts the two free coordinates of an approximate pointer candidate into exact decimals.
/// The coordinate normal to the selected plane is retained exactly from the existing point.
public enum SpatialPointMoveQuantizer {
    private static let denominator: Int64 = 1_000_000
    private static let scale = Double(denominator)

    /// Requires certified solver arithmetic uncertainty to fit within one half of the decimal step.
    /// This checks arithmetic error separately from the measured snap error returned by `quantize`.
    public static func arithmeticErrorFitsDecimalBudget(
        _ radius: SpatialPoint3DErrorRadius?,
        on constraint: SpatialPointMoveConstraint
    ) -> Bool {
        guard let radius else { return false }
        let freeCoordinateRadius: Double
        switch constraint {
        case .xy: freeCoordinateRadius = max(radius.x, radius.y)
        case .xz: freeCoordinateRadius = max(radius.x, radius.z)
        case .yz: freeCoordinateRadius = max(radius.y, radius.z)
        }
        return freeCoordinateRadius.isFinite && freeCoordinateRadius <= SpatialPointMoveQuantization.maximumSnapError
    }

    public static func quantize<Key: Hashable & Codable & Sendable>(
        candidate: SpatialPoint3D,
        preserving current: SpatialFreePointDefinition<Key>,
        on constraint: SpatialPointMoveConstraint
    ) throws -> SpatialPointMoveQuantization {
        var x = current.x
        var y = current.y
        var z = current.z
        let snapError: Double

        switch constraint {
        case .xy:
            let (roundedX, xError) = try exactDecimal(candidate.x)
            let (roundedY, yError) = try exactDecimal(candidate.y)
            x = roundedX
            y = roundedY
            snapError = max(xError, yError)
        case .xz:
            let (roundedX, xError) = try exactDecimal(candidate.x)
            let (roundedZ, zError) = try exactDecimal(candidate.z)
            x = roundedX
            z = roundedZ
            snapError = max(xError, zError)
        case .yz:
            let (roundedY, yError) = try exactDecimal(candidate.y)
            let (roundedZ, zError) = try exactDecimal(candidate.z)
            y = roundedY
            z = roundedZ
            snapError = max(yError, zError)
        }

        return SpatialPointMoveQuantization(x: x, y: y, z: z, maximumCoordinateSnapError: snapError)
    }

    private static func exactDecimal(_ value: Double) throws -> (ExactNumber, Double) {
        guard value.isFinite else { throw SpatialPointMoveQuantizationError.coordinateOutOfRange }
        let numerator = try exactRoundedNumerator(value)
        guard let exact = try? ExactNumber(numerator: numerator, denominator: denominator) else {
            throw SpatialPointMoveQuantizationError.coordinateOutOfRange
        }
        let represented = Double(exact.numerator) / Double(exact.denominator)
        let difference = value - represented
        guard represented.isFinite, difference.isFinite,
              let representedError = upwardSum(abs(difference), represented.ulp),
              let errorBound = upwardSum(representedError, difference.ulp) else {
            throw SpatialPointMoveQuantizationError.coordinateOutOfRange
        }
        return (exact, min(errorBound, SpatialPointMoveQuantization.maximumSnapError))
    }

    /// Rounds the exact binary64 value multiplied by the decimal scale, without first rounding the product.
    private static func exactRoundedNumerator(_ value: Double) throws -> Int64 {
        let bits = value.bitPattern
        let negative = (bits >> 63) != 0
        let exponentBits = Int((bits >> 52) & 0x7ff)
        let fraction = bits & 0x000f_ffff_ffff_ffff
        let significand: UInt64
        let binaryExponent: Int
        if exponentBits == 0 {
            significand = fraction
            binaryExponent = -1074
        } else {
            significand = (1 << 52) | fraction
            binaryExponent = exponentBits - 1023 - 52
        }
        guard significand != 0 else { return 0 }
        guard binaryExponent < 0 else { throw SpatialPointMoveQuantizationError.coordinateOutOfRange }

        let shift = -binaryExponent
        let (high, low) = significand.multipliedFullWidth(by: UInt64(denominator))
        let magnitude: UInt64
        if shift > 73 {
            magnitude = 0
        } else {
            guard var quotient = shiftedProduct(high: high, low: low, by: shift) else {
                throw SpatialPointMoveQuantizationError.coordinateOutOfRange
            }
            // For division by 2^shift, this bit is set exactly when the remainder is at least one half.
            if productBit(high: high, low: low, at: shift - 1) {
                let (rounded, overflow) = quotient.addingReportingOverflow(1)
                guard !overflow else { throw SpatialPointMoveQuantizationError.coordinateOutOfRange }
                quotient = rounded
            }
            magnitude = quotient
        }

        if negative {
            let negativeLimit = UInt64(Int64.max) + 1
            guard magnitude <= negativeLimit else { throw SpatialPointMoveQuantizationError.coordinateOutOfRange }
            return magnitude == negativeLimit ? .min : -Int64(magnitude)
        }
        guard magnitude <= UInt64(Int64.max) else {
            throw SpatialPointMoveQuantizationError.coordinateOutOfRange
        }
        return Int64(magnitude)
    }

    private static func shiftedProduct(high: UInt64, low: UInt64, by shift: Int) -> UInt64? {
        if shift < 64 {
            guard high >> shift == 0 else { return nil }
            return (low >> shift) | (high << (64 - shift))
        }
        if shift == 64 { return high }
        return high >> (shift - 64)
    }

    private static func productBit(high: UInt64, low: UInt64, at position: Int) -> Bool {
        if position < 64 { return (low & (UInt64(1) << position)) != 0 }
        return (high & (UInt64(1) << (position - 64))) != 0
    }

    private static func upwardSum(_ lhs: Double, _ rhs: Double) -> Double? {
        let sum = lhs + rhs
        guard sum.isFinite, sum >= 0 else { return nil }
        let upper = sum.nextUp
        return upper.isFinite ? upper : nil
    }
}
