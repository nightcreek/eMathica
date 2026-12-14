import Formula

/// Decodes the existing MathKeyboard 3D parametric template without converting
/// notation to text. A tuple is accepted only as the complete submitted value.
package struct SpaceKeyboardParametricFormula {
    package let x: Formula
    package let y: Formula
    package let z: Formula

    package enum Error: Swift.Error, Equatable {
        case standaloneTupleRequired
        case threeCoordinatesRequired
        case incompleteCoordinate(Int)
    }

    package static func hasTopLevelTuple(in formula: Formula) -> Bool {
        formula.content.contains { node in
            guard case .template(let template) = node,
                  case .parametric = template.kind else { return false }
            return true
        }
    }

    package init(_ formula: Formula) throws {
        guard formula.content.count == 1,
              case .template(let template) = formula.content[0],
              case .parametric(let dimensions) = template.kind else {
            throw Error.standaloneTupleRequired
        }
        guard dimensions == 3 else { throw Error.threeCoordinatesRequired }
        func component(_ index: Int) throws -> Formula {
            guard let content = template.content(for: .component(index)), !content.isEmpty else {
                throw Error.incompleteCoordinate(index)
            }
            return try Formula(content: content)
        }
        x = try component(0)
        y = try component(1)
        z = try component(2)
    }
}

extension SpaceKeyboardParametricFormula.Error: CustomStringConvertible {
    package var description: String {
        switch self {
        case .standaloneTupleRequired:
            "请单独输入完整的三维参数方程模板。"
        case .threeCoordinatesRequired:
            "三维参数方程需要 x、y、z 三个坐标。"
        case .incompleteCoordinate(let index):
            "请补全第 \(index + 1) 个坐标再绘制。"
        }
    }
}
