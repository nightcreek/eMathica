import Foundation

enum SpaceSamplingStatusDescription {
    static func coverage(omitted: Int, expected: Int, gaps: String) -> String {
        guard omitted > 0 else { return "0 undefined samples" }
        let percentage = Double(omitted) / Double(expected) * 100
        return "\(omitted.formatted()) undefined samples (\(String(format: "%.1f", percentage))%); \(gaps)"
    }
}
