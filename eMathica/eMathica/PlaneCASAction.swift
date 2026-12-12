import MathSemantics
import PlaneFeature
import SymbolicComputation

/// A typed symbolic candidate tied to the currently accepted Plane function definition.
struct PlaneCASCandidate {
    let sourceBasis: FunctionDefinitionBasis
    let result: SymbolicTransformationResult

    func matches(_ source: PlaneFunctionDownstreamInput?) -> Bool {
        guard let source else { return false }
        return sourceBasis == FunctionDefinitionBasis(
            identity: source.functionIdentity,
            revision: source.sourceRevision
        )
    }
}

/// App composition that makes a user-requested CAS transformation without replacing Formula.
enum PlaneCASAction {
    static func differentiate(_ source: PlaneFunctionDownstreamInput) -> PlaneCASCandidate {
        let context = SymbolicComputationContext(functionDomainCondition: source.domainCondition)
        return PlaneCASCandidate(
            sourceBasis: FunctionDefinitionBasis(identity: source.functionIdentity, revision: source.sourceRevision),
            result: SymbolicComputationEngine().differentiate(
                source.output, withRespectTo: source.parameter, context: context
            )
        )
    }
}
