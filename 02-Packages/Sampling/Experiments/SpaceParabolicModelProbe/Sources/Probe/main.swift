import SpaceFeature

let r = 1.0
let surface = try SpaceParametricSurfaceExpressionParser.parse(
    x: "u", y: "v", z: "(u^2 + v^2) / 2"
)
let sampler = SpaceParametricSurfaceSampler()
for n in [2, 4, 8, 16, 32, 64, 128, 256] {
    let mesh = try sampler.sample(surface, uRange: -r...r, vRange: -r...r, subdivisions: n)
    let side = n + 1
    let step = 2 * r / Double(n)
    var maximumDiagonalMidpointResidual = 0.0
    for row in 0..<n {
        for column in 0..<n {
            let lowerLeft = mesh.vertices[row * side + column]
            let upperRight = mesh.vertices[(row + 1) * side + column + 1]
            let u = -r + (Double(column) + 0.5) * step
            let v = -r + (Double(row) + 0.5) * step
            let exact = (u * u + v * v) / 2
            let chord = (lowerLeft.z + upperRight.z) / 2
            maximumDiagonalMidpointResidual = max(maximumDiagonalMidpointResidual, abs(exact - chord))
        }
    }
    let predicted = r * r / Double(n * n)
    let q = 3 * side * side
    print("PARABOLIC_SPACE n=\(n) vertices=\(mesh.vertices.count) triangles=\(mesh.triangleCount) component_calls=\(q) diagonal_midpoint_max=\(maximumDiagonalMidpointResidual) exact_model=\(predicted) bound=\(step * step / 3)")
    guard mesh.vertices.count == side * side,
          mesh.triangleCount == 2 * n * n,
          abs(maximumDiagonalMidpointResidual - predicted) <= max(1e-14, predicted * 1e-11) else {
        fatalError("regular-grid parabolic model mismatch at n=\(n)")
    }
}
