/// Iterative, ordered traversal shared by symbol collection and scope validation.
enum MathSemanticsTraversal {
    private enum WorkItem {
        case expression(Expr, depth: UInt)
        case condition(Condition, depth: UInt)
    }

    static func forEachSymbol(
        in expression: Expr,
        using budget: MathSemanticsResourceBudget,
        visit: (Symbol) throws -> Void
    ) throws {
        try walk(startingWith: .expression(expression, depth: 1), using: budget, visit: visit)
    }

    static func forEachSymbol(
        in condition: Condition,
        using budget: MathSemanticsResourceBudget,
        visit: (Symbol) throws -> Void
    ) throws {
        try walk(startingWith: .condition(condition, depth: 1), using: budget, visit: visit)
    }

    private static func walk(
        startingWith root: WorkItem,
        using budget: MathSemanticsResourceBudget,
        visit: (Symbol) throws -> Void
    ) throws {
        var pending = [root]
        var visitedCount: UInt = 0

        while let item = pending.popLast() {
            visitedCount += 1
            guard visitedCount <= budget.maximumSemanticNodeCount else {
                throw MathSemanticsResourceLimitExceeded(
                    limit: .semanticNodeCount,
                    maximum: budget.maximumSemanticNodeCount,
                    observedAtLeast: visitedCount
                )
            }

            switch item {
            case .expression(let expression, let depth):
                guard depth <= budget.maximumExpressionDepth else {
                    throw MathSemanticsResourceLimitExceeded(
                        limit: .expressionDepth,
                        maximum: budget.maximumExpressionDepth,
                        observedAtLeast: depth
                    )
                }
                try appendChildren(of: expression, at: depth, to: &pending, visitedCount: visitedCount, budget: budget)
                if case .symbol(let symbol) = expression {
                    try MathSemanticsResourceCheck.checkLength(
                        of: symbol.name,
                        maximum: budget.maximumDisplayNameLength,
                        limit: .displayNameLength
                    )
                    try visit(symbol)
                }

            case .condition(let condition, let depth):
                guard depth <= budget.maximumConditionDepth else {
                    throw MathSemanticsResourceLimitExceeded(
                        limit: .conditionDepth,
                        maximum: budget.maximumConditionDepth,
                        observedAtLeast: depth
                    )
                }
                try appendChildren(of: condition, at: depth, to: &pending, visitedCount: visitedCount, budget: budget)
            }
        }
    }

    private static func appendChildren(
        of expression: Expr,
        at depth: UInt,
        to pending: inout [WorkItem],
        visitedCount: UInt,
        budget: MathSemanticsResourceBudget
    ) throws {
        switch expression {
        case .number, .pi, .symbol:
            break
        case .unary(_, let operand), .sine(let operand), .cosine(let operand), .tangent(let operand), .hyperbolicSine(let operand), .hyperbolicCosine(let operand), .hyperbolicTangent(let operand), .arctangent(let operand), .exponential(let operand), .naturalLogarithm(let operand), .absoluteValue(let operand), .floor(let operand), .ceiling(let operand), .sign(let operand):
            try reserve(1, pending: pending, visitedCount: visitedCount, budget: budget)
            pending.append(.expression(operand, depth: depth + 1))
        case .binary(_, let lhs, let rhs):
            try reserve(2, pending: pending, visitedCount: visitedCount, budget: budget)
            pending.append(.expression(rhs, depth: depth + 1))
            pending.append(.expression(lhs, depth: depth + 1))
        case .logarithm(let base, let argument):
            try reserve(2, pending: pending, visitedCount: visitedCount, budget: budget)
            pending.append(.expression(argument, depth: depth + 1))
            pending.append(.expression(base, depth: depth + 1))
        case .minimum(let lhs, let rhs), .maximum(let lhs, let rhs):
            try reserve(2, pending: pending, visitedCount: visitedCount, budget: budget)
            pending.append(.expression(rhs, depth: depth + 1))
            pending.append(.expression(lhs, depth: depth + 1))
        }
    }

    private static func appendChildren(
        of condition: Condition,
        at depth: UInt,
        to pending: inout [WorkItem],
        visitedCount: UInt,
        budget: MathSemanticsResourceBudget
    ) throws {
        switch condition {
        case .comparison(_, let lhs, let rhs):
            try reserve(2, pending: pending, visitedCount: visitedCount, budget: budget)
            pending.append(.expression(rhs, depth: 1))
            pending.append(.expression(lhs, depth: 1))
        case .allOf(let conditions):
            try reserve(conditions.count, pending: pending, visitedCount: visitedCount, budget: budget)
            for child in conditions.reversed() {
                pending.append(.condition(child, depth: depth + 1))
            }
        case .isDefined(let expression):
            try reserve(1, pending: pending, visitedCount: visitedCount, budget: budget)
            pending.append(.expression(expression, depth: 1))
        }
    }

    /// Rejects before an unusually wide child list can be copied into the work stack.
    private static func reserve(
        _ additional: Int,
        pending: [WorkItem],
        visitedCount: UInt,
        budget: MathSemanticsResourceBudget
    ) throws {
        let pendingCount = UInt(pending.count)
        let additionalCount = UInt(additional)
        let (withPending, firstOverflow) = visitedCount.addingReportingOverflow(pendingCount)
        let (lowerBound, secondOverflow) = withPending.addingReportingOverflow(additionalCount)
        guard !firstOverflow, !secondOverflow,
              lowerBound <= budget.maximumSemanticNodeCount else {
            let observed = firstOverflow || secondOverflow
                ? UInt.max
                : lowerBound
            throw MathSemanticsResourceLimitExceeded(
                limit: .semanticNodeCount,
                maximum: budget.maximumSemanticNodeCount,
                observedAtLeast: observed
            )
        }
    }
}

public extension Expr {
    /// Returns symbol references in structural order, preserving repeated references.
    /// Traversal is iterative and stops when the supplied resource budget is exceeded.
    func symbols(using budget: MathSemanticsResourceBudget = .firstStage) throws -> [Symbol] {
        var result: [Symbol] = []
        try MathSemanticsTraversal.forEachSymbol(in: self, using: budget) { result.append($0) }
        return result
    }
}

public extension Condition {
    /// Returns symbol references in structural order, preserving repeated references.
    /// Traversal is iterative and stops when the supplied resource budget is exceeded.
    func symbols(using budget: MathSemanticsResourceBudget = .firstStage) throws -> [Symbol] {
        var result: [Symbol] = []
        try MathSemanticsTraversal.forEachSymbol(in: self, using: budget) { result.append($0) }
        return result
    }
}
