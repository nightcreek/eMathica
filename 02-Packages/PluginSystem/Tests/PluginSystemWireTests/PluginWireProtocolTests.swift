import Foundation
import Testing
@testable import PluginSystemWire

private let checkCurveOperation = PluginWireOperationDescriptor(
    identifier: "plane.check-curve",
    contractVersion: "1",
    requestFormatIdentifier: "application/vnd.emathica.plane-check+json",
    responseFormatIdentifier: "application/vnd.emathica.plane-report+json"
)

private let sampleFunctionOperation = PluginWireOperationDescriptor(
    identifier: "plane.sample-function",
    contractVersion: "2",
    requestFormatIdentifier: "application/vnd.emathica.function-request+json",
    responseFormatIdentifier: "application/vnd.emathica.sampling-report+json"
)

@Test func handshakeRoundTripsManifestAndCapabilityRequirements() throws {
    let manifest = PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.plugins.sampling-inspector",
        pluginVersion: "1.2.0",
        displayName: "Sampling Inspector",
        operations: [checkCurveOperation],
        capabilityRequirements: [
            PluginWireCapabilityRequirementDescriptor(
                capability: sampleFunctionOperation,
                requirement: .required
            )
        ]
    )
    let message = PluginWireMessage.handshake(manifest)
    let codec = PluginWireCodec()

    let frame = try codec.encode(message)
    let decoded = try codec.decode(frame)

    #expect(decoded == message)
    #expect(decoded.kind == .handshake)
    #expect(decoded.manifest?.capabilityRequirements.first?.capability == sampleFunctionOperation)
}

@Test func hostHandshakeRequestCorrelatesThePluginManifestResponse() throws {
    let codec = PluginWireCodec()
    let request = PluginWireMessage.handshakeRequest()
    let manifest = PluginWireManifest(
        pluginIdentifier: "org.example.plugin",
        pluginVersion: "1.0.0",
        displayName: "Example Plugin",
        operations: [checkCurveOperation]
    )
    let response = PluginWireMessage.handshake(manifest, replyingTo: request.messageID)

    let decodedRequest = try codec.decode(codec.encode(request))
    let decodedResponse = try codec.decode(codec.encode(response))

    #expect(decodedRequest.kind == .handshakeRequest)
    #expect(decodedResponse.kind == .handshake)
    #expect(decodedResponse.replyToMessageID == decodedRequest.messageID)
    #expect(decodedResponse.manifest == manifest)
}

@Test func invocationAndCapabilityResultKeepSessionCallAndMessageCorrelation() throws {
    let sessionID = UUID()
    let callID = UUID()
    let codec = PluginWireCodec()
    let invocation = PluginWireMessage.invocation(
        sessionID: sessionID,
        callID: callID,
        operation: checkCurveOperation,
        payload: Data(#"{"expression":"x^20"}"#.utf8)
    )
    let decodedInvocation = try codec.decode(codec.encode(invocation))

    let capabilityCall = PluginWireMessage.capabilityRequest(
        sessionID: sessionID,
        callID: callID,
        capability: sampleFunctionOperation,
        payload: Data(#"{"sourceRevision":8}"#.utf8)
    )
    let decodedCapabilityCall = try codec.decode(codec.encode(capabilityCall))
    let capabilityResponse = PluginWireMessage.capabilityResult(
        replyingTo: decodedCapabilityCall,
        capability: sampleFunctionOperation,
        payload: Data(#"{"status":"completed","samples":33}"#.utf8)
    )
    let decodedCapabilityResponse = try codec.decode(codec.encode(capabilityResponse))

    #expect(decodedInvocation.sessionID == sessionID)
    #expect(decodedInvocation.callID == callID)
    #expect(decodedInvocation.operation == checkCurveOperation)
    #expect(decodedCapabilityResponse.replyToMessageID == decodedCapabilityCall.messageID)
    #expect(decodedCapabilityResponse.sessionID == sessionID)
    #expect(decodedCapabilityResponse.callID == callID)
    #expect(decodedCapabilityResponse.payloadFormatIdentifier == sampleFunctionOperation.responseFormatIdentifier)
}

@Test func failureResultPreservesStableClassificationAndCorrelation() throws {
    let invocation = PluginWireMessage.invocation(
        sessionID: UUID(),
        callID: UUID(),
        operation: checkCurveOperation,
        payload: Data("{}".utf8)
    )
    let failure = PluginWireFailure(code: .incompatibleContract, message: "Host provides version 1; plugin requires version 2.")
    let result = PluginWireMessage.invocationResult(
        replyingTo: invocation,
        operation: checkCurveOperation,
        failure: failure
    )
    let decoded = try PluginWireCodec().decode(try PluginWireCodec().encode(result))

    #expect(decoded.replyToMessageID == invocation.messageID)
    #expect(decoded.failure == failure)
    #expect(decoded.payload == nil)
    #expect(decoded.payloadFormatIdentifier == nil)
}

@Test func compatibleMinorVersionIsAcceptedBySameMajorCodec() throws {
    let version = PluginWireProtocolVersion(major: 1, minor: 7)
    let manifest = PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.plugins.minor-check",
        pluginVersion: "1.0.0",
        displayName: "Minor Version Check",
        protocolVersion: version,
        operations: [checkCurveOperation]
    )
    let message = PluginWireMessage.handshake(manifest)

    let decoded = try PluginWireCodec().decode(try PluginWireCodec().encode(message))

    #expect(decoded.protocolVersion == version)
}

@Test func codecRejectsDifferentMajorVersionsAndOversizedFrames() throws {
    let newerVersion = PluginWireProtocolVersion(major: 2, minor: 0)
    let newerManifest = PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.plugins.future",
        pluginVersion: "2.0.0",
        displayName: "Future Plugin",
        protocolVersion: newerVersion,
        operations: [checkCurveOperation]
    )
    let newerFrame = try PluginWireCodec(supportedVersion: newerVersion)
        .encode(.handshake(newerManifest))

    #expect(throws: PluginWireCodecError.unsupportedMajorVersion(received: 2, supported: 1)) {
        try PluginWireCodec().decode(newerFrame)
    }

    let invocation = PluginWireMessage.invocation(
        sessionID: UUID(),
        callID: UUID(),
        operation: checkCurveOperation,
        payload: Data(repeating: 0x61, count: 256)
    )
    let encodedSize = try PluginWireCodec().encode(invocation).count
    #expect(encodedSize > 64)
    #expect(throws: PluginWireCodecError.frameTooLarge(received: encodedSize, maximum: 64)) {
        try PluginWireCodec(maximumFrameSize: 64).encode(invocation)
    }
}

@Test func codecRejectsMalformedAndStructurallyInvalidFrames() throws {
    let codec = PluginWireCodec()
    #expect(throws: PluginWireCodecError.malformedFrame) {
        try codec.decode(Data("{not json}".utf8))
    }

    let invalidRequest = Data(#"{"protocolVersion":{"major":1,"minor":0},"messageID":"00000000-0000-0000-0000-000000000001","kind":"invoke"}"#.utf8)
    #expect(throws: PluginWireCodecError.invalidMessage("request fields do not match the message kind")) {
        try codec.decode(invalidRequest)
    }
}

@Test func codecRequiresPositiveFrameLimit() throws {
    let handshake = PluginWireMessage.handshake(PluginWireManifest(
        pluginIdentifier: "cc.nightcreek.plugins.invalid-limit",
        pluginVersion: "1",
        displayName: "Invalid Limit",
        operations: [checkCurveOperation]
    ))

    #expect(throws: PluginWireCodecError.invalidConfiguration) {
        try PluginWireCodec(maximumFrameSize: 0).encode(handshake)
    }
}
