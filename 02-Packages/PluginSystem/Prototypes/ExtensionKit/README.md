# ExtensionKit prototype (macOS 26+)

This isolated Xcode project evaluates the ExtensionKit boundary. It does not add a platform target to eMathica, change eMathica entitlements, or change the app deployment target.

The current prototype uses the standard ExtensionKit execution boundary. An Enhanced Security variant was investigated on 2026-11-21, but the extension process rejected its first XPC check-in with `malformed checkin_info`; the production and prototype Enhanced Security wiring was reverted pending a reproducible root cause. Do not treat that experiment as a supported or accepted route.

The project contains three routes that bind to the same generated host extension point:

- `PluginPointHost` embeds `PluginProbeHost.appex` at `Contents/Extensions`. This route verifies a host-bundled extension process, PluginSystem wire handshake, typed remote endpoint invocation, a plugin-to-host capability callback, and session shutdown over NSXPC. The embedded extension bundle ID is prefixed by the host app bundle ID.
- `PluginPointHost` also embeds `PluginSessionProbe.appex`. This separate extension uses `AppExtensionProcess.makeXPCSession()` and the native XPC peer requirement API. It verifies the same-team requirement plus the extension signing identifier in both directions, performs PluginSystem wire calls, and calls a typed host capability from a remote operation. The production runtime probe exercises the reverse call, three concurrent invocations, callback cancellation, active-call disconnect, and reconnect.
- `PluginProvider` embeds `PluginProbe.appex` at `Contents/Extensions`. This models a separate provider app and was used to verify that the system reports an external extension as unapproved until approval. It has a separate provider-prefixed bundle ID. Its manifest includes `emathica.plane.sampling.inspect` and `probe.echo`; a small prototype plugin package consumes the public `PlaneFeatureApple` wire DTO and returns bounded point/interval findings. The operation package has focused SwiftPM tests. The Provider implementation is build-verified only; it has not been selected, approved, launched, or invoked.

The embedded extensions bind to `cc.nightcreek.pluginprobe.host.PluginProbe`; the host enables Xcode source generation for its `PluginPointHost.appexpt` descriptor. The Host links the local runtime products it exercises. `PluginSystemWire` is linked into the extensions that exchange PluginSystem frames; the `PluginSessionProbeExtension` also links `PluginSystemTransport` to construct its typed reverse-capability client.

`PluginProvider` normally binds to the production host signing identifier `eMathica.eMathica`. ExtensionKit's `AppExtensionPoint.Identifier` initializer requires a `StaticString`, so the host identity is selected at compile time rather than read and interpolated from the Provider's plist. To build a Provider variant for the isolated Release host used by the workflow acceptance, pass both the matching plist setting and Swift compilation condition:

```sh
xcodebuild \
  -project 02-Packages/PluginSystem/Prototypes/ExtensionKit/PluginPointHost.xcodeproj \
  -scheme PluginProvider \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/emathica-plugin-provider-isolated-host-release \
  CODE_SIGNING_ALLOWED=NO \
  PLUGIN_HOST_SIGNING_IDENTIFIER=cc.nightcreek.eMathica.pluginworkflowacceptance \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) PLUGIN_HOST_ISOLATED_ACCEPTANCE' \
  build
```

This produces an isolated test artifact whose extension point and compiled binding match that host. It is not the normal Provider build and must not be installed or approved as the production Provider.

## Build

From the repository root:

```sh
xcodebuild \
  -project 02-Packages/PluginSystem/Prototypes/ExtensionKit/PluginPointHost.xcodeproj \
  -scheme PluginPointHost \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/emathica-plugin-extensionkit-prototype build

xcodebuild \
  -project 02-Packages/PluginSystem/Prototypes/ExtensionKit/PluginPointHost.xcodeproj \
  -scheme PluginProvider \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/emathica-plugin-extensionkit-prototype build
```

The project disables Xcode signing. To run the embedded route, sign the extension first and then its containing host app:

```sh
product=/tmp/emathica-plugin-extensionkit-prototype/Build/Products/Debug/PluginPointHost.app
codesign --force --sign - --timestamp=none --options runtime \
  "$product/Contents/Extensions/PluginProbeHost.appex"
codesign --force --sign - --timestamp=none --options runtime \
  "$product/Contents/Extensions/PluginSessionProbe.appex"
codesign --force --sign - --timestamp=none --options runtime "$product"
codesign --verify --deep --strict "$product"
"$product/Contents/MacOS/PluginPointHost"
```

Observed on macOS 27.2:

```text
point=cc.nightcreek.pluginprobe.host.PluginProbe
available=1 disabled=0 unapproved=1
identity=<runtime identity> bundle=cc.nightcreek.pluginprobe.host.PluginProbe
xpc-expected-peer-identifier=cc.nightcreek.pluginprobe.host.PluginProbe
xpc-peer-verified=cc.nightcreek.pluginprobe.host.PluginProbe;pid=<runtime pid>
wire-xpc-response=extension:host:plugin-wire-probe
concurrent-xpc-results=extension:host:parallel-a,extension:host:parallel-b,extension:host:parallel-c
wire-xpc-cancellation=acknowledged
```

The monitor returned the embedded extension identity and `AppExtensionProcess` started it. The host then received the extension's `PluginWireMessage` manifest, validated the required host capability, accepted a session, and invoked the typed `probe.echo` endpoint over an NSXPC request/reply. While handling it, the extension called the authorized `host.decorate` capability over the reverse direction of the same NSXPC connection. Three concurrent calls returned matching call results. A fourth invocation requested a 10-second delay; after the host observed its capability request and cancelled the task, the extension returned a cancellation response in under two seconds. The host then ended the wire session. The run also reported `unapprovedCount=1`; the embedded identity completed successfully in that same run. The prototype has not established what this counter means as an approval policy signal, so do not use it alone to infer launch authorization.

## Peer identity and disconnect probes

Before accepting a PluginSystem manifest, the Host resolves the connected process using `NSXPCConnection.processIdentifier`, asks Security for that process's dynamic `SecCode`, and checks it against the expected extension signing identifier. The extension performs the matching check against the host identifier before accepting the XPC connection. The extension identifier must also match the host's ExtensionFoundation discovery result. The Host does not activate the wire manifest or grant host capabilities until its peer check succeeds.

Run the normal probe after signing the embedded extension and host as shown above. The output includes `xpc-peer-verified=...`, the bidirectional wire response, concurrent results, and cancellation acknowledgement. Two additional modes exercise rejection and invalidation:

```sh
"$product/Contents/MacOS/PluginPointHost" --reject-peer-requirement
"$product/Contents/MacOS/PluginPointHost" --disconnect-during-invocation
```

`--reject-peer-requirement` substitutes a deliberately wrong expected extension identifier and must print `wire-xpc-peer-rejection=verified` before any capability is activated. `--disconnect-during-invocation` invalidates the active connection and must print `wire-xpc-session-revoked=peer-invalidated` and `wire-xpc-disconnect=active-call-failed-session-revoked`.

The prototype uses an ad-hoc signature and checks bundle identifiers only; it does not establish a trusted publisher or team identity for third-party plugins. `NSXPCConnection` exposes the peer PID here, not its audit token, so this PID-based Security lookup is not evidence of an audit-token-bound production trust policy. A production external-plugin route still needs a deliberate publisher/trust model, real signing identities, and a review of the strongest peer identity API available for its transport. In this ExtensionKit prototype, `NSXPCConnection.setCodeSigningRequirement` crashed inside libxpc when applied to the connection returned by `AppExtensionProcess.makeXPCConnection()`, so that API is not used on this route.

## Native XPCSession peer-requirement probe

The XPCSession route requires both the Host and embedded extensions to use a valid Apple Development signing identity from the same team. An ad-hoc signature cannot satisfy `isFromSameTeam(andMatchesSigningIdentifier:)`. Sign the two embedded extensions first, then the Host app with the same identity:

```sh
product=/tmp/emathica-plugin-extensionkit-xpcsession/Build/Products/Debug/PluginPointHost.app
signing_identity='<Apple Development identity hash>'
codesign --force --sign "$signing_identity" --timestamp=none --options runtime \
  "$product/Contents/Extensions/PluginProbeHost.appex"
codesign --force --sign "$signing_identity" --timestamp=none --options runtime \
  "$product/Contents/Extensions/PluginSessionProbe.appex"
codesign --force --sign "$signing_identity" --timestamp=none --options runtime "$product"
codesign --verify --deep --strict "$product"
```

Run the native XPCSession exchange and its negative peer-identity probe:

```sh
"$product/Contents/MacOS/PluginPointHost" --use-xpc-session
"$product/Contents/MacOS/PluginPointHost" --use-xpc-session --reject-xpc-session-peer
```

Observed on macOS 27.2 with a real same-team Apple Development signature:

```text
xpc-session-expected-peer=cc.nightcreek.pluginprobe.host.PluginSessionProbe
xpc-session-peer-requirement=accepted
wire-xpc-session-response=xpc-session:plugin-wire-session
wire-xpc-session-peer-rejection=verified;error=Peer forbidden (code signing)
```

The host configures its returned session with the expected peer requirement, then activates it before sending. The extension receives an inactive accepted session, configures the same-team host identifier requirement, and returns the accept decision. The positive run completed the PluginSystem wire handshake and typed `probe.echo` request. The negative run used an intentionally incorrect expected extension signing identifier; XPC rejected the first request before the host decoded the manifest or activated any capability. The probe's same-team policy demonstrates a host-bundled extension trust case only. It does not establish how a host should trust third-party extensions signed by other teams. The Xcode 27.2 SDK also provides `LightweightCodeRequirements.ProcessCodeRequirement` and `XPCPeerRequirement.codeRequirement`, which can combine an explicit team identifier and signing identifier; that API typechecks for macOS 26 in this worktree, but a different-team extension has not been run. The current SDK `AppExtensionIdentity` exposes the extension point, bundle identifier, name, and system identity, but no publisher Team ID. A host therefore needs a trusted installation or approval record that binds the selected extension to its verified team and signing identifier; it must not trust those values from the extension manifest. Production still needs an explicit publisher trust policy, update-signature continuity, and revocation rules.

## Production `PluginSystemMacOS` runtime probe

The `--use-plugin-system-runtime` Host mode exercises the production `PluginProviderAppInspector`, `PluginProviderTrustStore`, `PluginExtensionRuntimeHost`, and `PluginExtensionXPCSession` against the embedded same-team `PluginSessionProbe.appex`. It first writes an intentionally wrong signing identifier to a temporary trust archive and requires the production peer requirement to reject it. It then keeps the extension signing identifier correct, substitutes a different syntactically valid Team ID in the temporary trust record, and requires the same runtime peer requirement to reject that connection too. After restoring the inspected identity, it negotiates the wire manifest, invokes the typed `probe.echo` operation, invokes a second operation that calls the host's `host.decorate` typed capability through the public `PluginWireCapabilityClient`, sends three concurrent callback-backed requests, checks that each response matches its request, disconnects the session, and shuts down the runtime host. The probe removes its temporary trust directory on exit and does not modify eMathica's real trust store.

Production `PluginExtensionWireTransport.request` uses `XPCSession.send(_:replyHandler:)` for request/reply frames. A callback request can finish asynchronously, so the host retains its `XPCReceivedMessage`, hands the work to a separate queue, and replies to that exact message after the typed capability returns. Sending the capability result with the one-way `XPCSession.send(_:)` overload instead creates an independent message; the extension's pending reply handler does not receive that frame. The production callback probe reproduced `Underlying connection interrupted` with the one-way response and passed after the host used `XPCReceivedMessage.reply(_:)`. Apple documents `reply(_:)` as sending a response to the originator of that received message and warns against replying more than once. See [`XPCReceivedMessage.reply(_:)`](https://developer.apple.com/documentation/xpc/xpcreceivedmessage/reply%28_%3A%29) and [`XPCSession.setIncomingMessageHandler(_:)`](https://developer.apple.com/documentation/xpc/xpcsession/setincomingmessagehandler%28_%3A%29-5lu26).

The same production probe suspends a host capability until cancellation, cancels the remote endpoint task, and verifies that cancellation reaches the host capability. It then starts another callback, explicitly disconnects the active XPCSession, checks that the in-flight endpoint fails and the host capability is cancelled, reconnects through the same runtime host, and successfully invokes `probe.echo` on the new session. A further path has the embedded extension cancel its own XPCSession while an endpoint and a host capability are active. It verifies that the endpoint fails, the capability is cancelled, the session closes and leaves the runtime registry, and a fresh connection works. Another path sends a malformed wire frame while a remote invocation is pending; the host returns the codec error to that call, closes the session, clears the registry, and reconnects successfully. The probe also records the extension PID, suspends a host capability, and invokes a test operation that sends `SIGKILL` to its own extension process. The production runtime fails both in-flight calls, cancels the capability, clears the old session, starts a new process with a different PID, and successfully invokes a typed endpoint.

An additional idle-process path completes a `probe.process-identifier` request and waits until there are no outstanding calls, then the host sends `SIGKILL` directly to that embedded extension PID. Without a pending request to discover the death, the production runtime observes session closure, removes the old registration, and permits an explicit reconnect that starts a new PID and completes `probe.echo`. This is controlled same-team fault injection; it verifies idle process-exit observation and recovery, but does not establish behavior for an uncontrolled system failure or an external-provider interruption/crash.

The probe exposed a production transport lifecycle defect: an XPC request/reply send failure previously failed only that pending request and left the session's host capabilities active. `PluginExtensionWireTransport` now treats a send/reply failure or XPC cancellation callback as terminal: it stops accepting capability requests, ends the active capability session, fails every pending request while preserving the underlying transport error, and notifies `PluginExtensionXPCSession` to close the process and runtime registration. Explicit local close still uses the ordinary cancellation error. Recovery uses a fresh connection and handshake; the runtime does not replay an invocation whose remote execution result is unknown.

Build the Host scheme and sign its embedded extensions before signing the Host app with a valid Apple Development identity from the same team:

```sh
xcodebuild -quiet \
  -project 02-Packages/PluginSystem/Prototypes/ExtensionKit/PluginPointHost.xcodeproj \
  -scheme PluginPointHost \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/emathica-plugin-xpc-process-crash \
  CODE_SIGNING_ALLOWED=NO build

product=/tmp/emathica-plugin-xpc-process-crash/Build/Products/Debug/PluginPointHost.app
signing_identity='<Apple Development identity hash>'
codesign --force --sign "$signing_identity" --timestamp=none --options runtime \
  "$product/Contents/Extensions/PluginProbeHost.appex"
codesign --force --sign "$signing_identity" --timestamp=none --options runtime \
  "$product/Contents/Extensions/PluginSessionProbe.appex"
codesign --force --sign "$signing_identity" --timestamp=none --options runtime "$product"
codesign --verify --deep --strict "$product"
"$product/Contents/MacOS/PluginPointHost" --use-plugin-system-runtime
```

This verifies the production session/runtime code over a real XPCSession with an embedded test extension. It does not verify external Provider installation, user trust UI, macOS approval, cross-team peer identity, or the production eMathica App window.

Observed from the production runtime probe on macOS 27.2:

```text
pluginsystem-runtime-peer-rejection=verified;error=Peer forbidden (code signing)
pluginsystem-runtime-team-rejection=verified;error=Peer forbidden (code signing)
pluginsystem-runtime-response=xpc-session:production-runtime-probe
pluginsystem-runtime-host-capability=xpc-session:reverse-capability-probe|host:reverse-capability-probe
pluginsystem-runtime-concurrent=xpc-session:parallel-a|host:parallel-a,xpc-session:parallel-b|host:parallel-b,xpc-session:parallel-c|host:parallel-c
pluginsystem-runtime-cancellation=acknowledged;host-capability-cancelled
pluginsystem-runtime-interruption=active-call-failed;capability-cancelled
pluginsystem-runtime-reconnect=verified
pluginsystem-runtime-peer-interruption=active-call-failed;capability-cancelled;session-closed
pluginsystem-runtime-peer-reconnect=verified
pluginsystem-runtime-process-crash=active-call-failed;capability-cancelled;session-closed
pluginsystem-runtime-process-restart=verified;old-pid=4632;new-pid=4633
pluginsystem-runtime-idle-process-termination=session-closed;registry-cleared;pid=4633
pluginsystem-runtime-idle-process-recovery=verified;old-pid=4633;new-pid=4634
pluginsystem-runtime-malformed-frame=call-failed;session-closed;registry-cleared
pluginsystem-runtime-malformed-frame-reconnect=verified
pluginsystem-runtime-disconnect=verified
pluginsystem-runtime-shutdown=complete
```

## External discovery probe

Sign the separate provider extension, then its containing app. The host app also needs to be signed:

```sh
product=/tmp/emathica-plugin-extensionkit-prototype/Build/Products/Debug
codesign --force --sign - --timestamp=none --options runtime \
  "$product/PluginProvider.app/Contents/Extensions/PluginProbe.appex"
codesign --force --sign - --timestamp=none --options runtime "$product/PluginProvider.app"
codesign --force --sign - --timestamp=none --options runtime \
  "$product/PluginPointHost.app/Contents/Extensions/PluginProbeHost.appex"
codesign --force --sign - --timestamp=none --options runtime "$product/PluginPointHost.app"
open -n "$product/PluginProvider.app"
"$product/PluginPointHost.app/Contents/MacOS/PluginPointHost"
```

Before adding the embedded route, the monitor reported `available=0 disabled=0 unapproved=1` for the external provider. Unregister the temporary provider app after discovery checks:

```sh
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u /tmp/emathica-plugin-extensionkit-prototype/Build/Products/Debug/PluginProvider.app
```

## Evidence boundary

The Host and Provider schemes built with Xcode 27.2/macOS 27.2 SDK for macOS 26.0; the Host ran on macOS 27.2. The NSXPC route remains the broader exercised transport path: it completed the PluginSystem wire handshake, typed endpoint invocation, reverse capability callback, a three-way concurrent request burst, active-call cancellation, and session shutdown. The native XPCSession probe separately completed a same-team/specific-signing-identifier positive handshake and typed endpoint call, and its intentionally incorrect signing identifier was rejected by XPC. The production `PluginSystemMacOS` runtime was run against the embedded same-team XPCSession extension: a wrong signing identifier and a wrong Team ID were independently rejected by the XPC peer requirement; the valid identity completed a typed endpoint call; the extension called the host capability and received its typed result; three concurrent callback-backed calls returned matching responses; cancellation reached the host capability; an active callback failed and its capability was cancelled on explicit disconnect; a peer-initiated XPCSession cancellation failed its active endpoint, cancelled the host capability, closed the runtime session, and allowed a fresh session to reconnect; a controlled `SIGKILL` during another active callback failed the in-flight calls, cancelled the host capability, removed the old session, relaunched the extension as a new PID, and completed a fresh typed endpoint call; and shutdown completed. The Team ID negative case changes only the temporary trust record, so it verifies rejection of a mismatched team claim but does not run a separately signed cross-team extension. This does not verify an external-provider interruption or crash. Neither route approves or launches an external third-party extension, establishes external-extension XPC, validates production sandbox entitlements, tests a macOS 26 device, or covers distribution, update, and uninstall policy. The prototype apps do not enable production App Sandbox entitlements. Do not treat this as eMathica App integration or a macOS 14 compatibility test.
