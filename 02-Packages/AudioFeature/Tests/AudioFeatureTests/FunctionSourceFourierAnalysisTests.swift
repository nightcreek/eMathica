import AudioCreation
import AudioFeature
import FunctionDefinitions
import Foundation
import MathSemantics
import NumericalComputation
import Testing

@Suite("Function source Fourier analysis")
struct FunctionSourceFourierAnalysisTests {
    @Test func samplesCallerDesignatedPeriodAndReusesAudioCreationAnalysis() throws {
        let function = try makeFunction { x in
            .cosine(.binary(
                .multiply,
                .binary(.multiply, .number(try! ExactNumber(numerator: 2)), .pi),
                .symbol(x)
            ))
        } condition: { x in
            .comparison(.greaterThanOrEqual, .symbol(x), .number(try! ExactNumber(numerator: 0)))
        }
        let request = try FunctionSourceFourierRequest(
            function: function,
            lowerBound: 0,
            upperBound: 1,
            sampleCount: 128,
            maximumSampleCount: 256,
            maximumHarmonicOrder: 4,
            maximumMultiplyAccumulates: 10_000
        )

        let result = try FunctionSourceFourierAnalyzer.analyze(request)

        #expect(result.functionIdentity == function.identity)
        #expect(result.inputSamples.count == 128)
        #expect(result.inputSamples.first == 1)
        #expect(result.inputSamples.last! < 1) // The upper endpoint is excluded.
        #expect(result.domainEvidence == .observedTrueAtEverySample(count: 128))
        #expect(abs(result.analysis.series.harmonics[0].cosine - 1) < 1e-12)
        #expect(abs(result.analysis.series.harmonics[0].sine) < 1e-12)
        #expect(result.analysis.maximumAbsoluteError < 1e-12)
    }

    @Test func rejectsFalseDomainObservationAndUndefinedFunctionSample() throws {
        let positiveOnly = try makeFunction { _ in .number(try! ExactNumber(numerator: 1)) } condition: { x in
            .comparison(.greaterThan, .symbol(x), .number(try! ExactNumber(numerator: 0)))
        }
        let request = try makeRequest(for: positiveOnly, lowerBound: 0, upperBound: 1)
        #expect(throws: FunctionSourceFourierError.conditionObservedFalse(sampleIndex: 0, input: 0)) {
            try FunctionSourceFourierAnalyzer.analyze(request)
        }

        let reciprocal = try makeFunction { x in
            .binary(.divide, .number(try! ExactNumber(numerator: 1)), .symbol(x))
        } condition: { _ in nil }
        #expect(throws: FunctionSourceFourierError.functionEvaluationFailed(
            sampleIndex: 0, input: 0, result: .undefined(.divisionByZero)
        )) {
            try FunctionSourceFourierAnalyzer.analyze(makeRequest(for: reciprocal, lowerBound: 0, upperBound: 1))
        }
    }

    @Test func rejectsUnresolvedConditionAndSampleBudgetOverflow() throws {
        let unresolved = try makeFunction { _ in .number(try! ExactNumber(numerator: 1)) } condition: { _ in
            .isDefined(.binary(
                .power,
                .number(try! ExactNumber(numerator: 0)),
                .number(try! ExactNumber(numerator: 0))
            ))
        }
        #expect(throws: FunctionSourceFourierError.conditionUnresolved(
            sampleIndex: 0,
            input: 0,
            result: .unsupported(.zeroToZeroPowerSemanticsUnresolved)
        )) {
            try FunctionSourceFourierAnalyzer.analyze(makeRequest(for: unresolved, lowerBound: 0, upperBound: 1))
        }

        #expect(throws: FunctionSourceFourierError.invalidBudget) {
            try FunctionSourceFourierRequest(
                function: unresolved,
                lowerBound: 0,
                upperBound: 1,
                sampleCount: 16,
                maximumSampleCount: 8,
                maximumHarmonicOrder: 2,
                maximumMultiplyAccumulates: 1_000
            )
        }
        #expect(throws: FunctionSourceFourierError.fourierAnalysisFailed(.analysisBudgetExceeded)) {
            try FunctionSourceFourierRequest(
                function: unresolved,
                lowerBound: 0,
                upperBound: 1,
                sampleCount: 32,
                maximumSampleCount: 64,
                maximumHarmonicOrder: 4,
                maximumMultiplyAccumulates: 1
            )
        }
    }

    @Test func cancellableJobStreamsCompletionAndReturnsCompleteAnalysis() async throws {
        let function = try makeFunction { x in .symbol(x) } condition: { _ in nil }
        let request = try FunctionSourceFourierRequest(
            function: function,
            lowerBound: -1,
            upperBound: 1,
            sampleCount: 128,
            maximumSampleCount: 128,
            maximumHarmonicOrder: 4,
            maximumMultiplyAccumulates: 10_000
        )
        let job = try FunctionSourceFourierAnalysisJob.start(
            request,
            progressIntervalSamples: 8,
            progressIntervalFourierWork: 16
        )
        var updates: [FunctionSourceFourierUpdate] = []
        for await update in job.updates { updates.append(update) }
        let result = try await job.value()

        #expect(result.inputSamples.count == request.sampleCount)
        #expect(result.analysis.reconstructedSamples.count == request.sampleCount)
        #expect(updates.first?.phase == .sampling)
        #expect(updates.contains(where: { $0.phase == .fourier(.calculatingCoefficients) }))
        #expect(updates.contains(where: { $0.phase == .fourier(.measuringError) }))
        #expect(updates.last?.state == .completed)
        #expect(updates.last?.completedFraction == 1)
    }

    @Test func cancellationDuringFunctionSamplingReturnsNoPartialResult() async throws {
        let function = try makeFunction { x in .symbol(x) } condition: { _ in nil }
        let request = try FunctionSourceFourierRequest(
            function: function,
            lowerBound: 0,
            upperBound: 1,
            sampleCount: 200_000,
            maximumSampleCount: 200_000,
            maximumHarmonicOrder: 0,
            maximumMultiplyAccumulates: 0
        )
        let job = try FunctionSourceFourierAnalysisJob.start(request, progressIntervalSamples: 32)
        job.cancel()

        await #expect(throws: FunctionSourceFourierJobError.self) {
            try await job.value()
        }
        var updates: [FunctionSourceFourierUpdate] = []
        for await update in job.updates { updates.append(update) }
        #expect(updates.last?.state == .cancelled)
        #expect(updates.last?.phase == .sampling)
    }

    private func makeRequest(
        for function: FunctionDefinition,
        lowerBound: Double,
        upperBound: Double
    ) throws -> FunctionSourceFourierRequest {
        try FunctionSourceFourierRequest(
            function: function,
            lowerBound: lowerBound,
            upperBound: upperBound,
            sampleCount: 32,
            maximumSampleCount: 64,
            maximumHarmonicOrder: 4,
            maximumMultiplyAccumulates: 10_000
        )
    }

    private func makeFunction(
        output: (Symbol) throws -> Expr,
        condition: (Symbol) -> Condition?
    ) throws -> FunctionDefinition {
        let (scope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        let parameter = try scope.symbol(for: declaration)
        return try FunctionDefinition(
            identity: FunctionDefinitionIdentity(rawValue: UUID()),
            parameters: [FunctionDefinitionParameter(parameter)],
            output: output(parameter),
            condition: condition(parameter),
            in: scope
        )
    }
}
