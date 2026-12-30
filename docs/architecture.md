# Cross-platform APRS audit and Apple architecture

## Reviewed revisions

| Codebase | Revision | Current integration |
|---|---|---|
| [APRSERJ64](https://github.com/kj4dxk/APRSERJ64/tree/6286ce53ff2e79a04005aa53359c14d68dd05988) | `6286ce5` | Compose Desktop/JVM uses the core through Gradle project `:core`, pinned at `eeefa47`. |
| [APRSERJa standalone](https://github.com/kj4dxk/APRSERJa/tree/a8d77e1) | `a8d77e1`, current Android release `2026.11.22.1047` | Android Java bridge and JavaScript map/chat in a WebView. Implements its own APRS client and offline OSM routing. |
| [aprs-core main](https://github.com/kj4dxk/aprs-core/tree/fcea42b8428c94b8e58f3a53ac2f5f91cb23a9c2) | `fcea42b` | Kotlin sources under `commonMain`, with a JVM Gradle build. Same sources can be consumed by an Apple Kotlin Multiplatform build. |

### What to consolidate

| Priority | Evidence | Core change and migration |
|---|---|---|
| 1. Reconcile core revisions | Windows pins the live-feed branch. Its three commits diverge from core main and overlap in `AprsProtocol.kt`, `AprsIsClient.kt`, and `RadioPacket.kt`. Its login version and redacted diagnostics are absent on main. | Reconcile position and RF envelope decoding with both branches' fixtures. Bring over the Windows login version and diagnostics behavior. Add captured or synthetic regression vectors without station credentials. Update the three app pins after running their compatibility suites. |
| 2. APRS-IS and station decoding | Standalone Android's `Main.java` handles the socket and login. `app.js:receive` parses TNC2 text, ordinary positions and addressed messages with regexes. Core already implements `AprsIsClient`, `AprsProtocol`, `AprsMessages`, `AprsFilters` and `AprsStationStore`. | Replace the Java socket and JS decoding with a small Kotlin bridge to the canonical client. Give the WebView typed station snapshots. Preserve the account, range filter and receive-only mode. Cover compressed positions, Mic-E, third-party packets, station aging and reconnect with shared fixtures. |
| 3. Reliable messaging | Android's `app.js:queueMessage/pump/receive` handles sequence, retry, ACK/REJ and dedup using WebView storage. Windows `ChatDatabase.kt` has account-scoped SQLite queries, retry state and durable history. Core `ChatSession.kt` already owns send/receive orchestration via `AprsMessageTransport` and `ChatRepository`. | Put delivery transitions, retry timing, wire-ID allocation rules and dedup keys in core. Give storage adapters atomic operations for pending claims, receive+dedup, ACK/REJ and outcome updates. Preserve full SSIDs, existing Android queues and history when migrating, verified-send gating, and retry after force-stop. Test stale ACKs, wire-ID wrap, account switches, reconnect and storage failures. |
| 4. GPS, beacon and radio | Windows `BeaconController.kt`, `GpsReceiver.kt`, `RadioPorts.kt`, `StandardQueries.kt` and `OperatingAutomation.kt` mix device I/O with packet formatting and decisions. Standalone Android emits location fixes through its Java bridge. Core already provides `BeaconEngine`, NMEA parsing, KISS/AX.25/AGW and RF routing policy. | Reuse those implementations. Extract remaining pure query response, telemetry formatting and scheduling decisions with injected fixes, capabilities and time. Retain device discovery, serial/BLE connections, dispatch and operating controls in the app adapters. |
| 5. Offline regional navigation | Android's `app.js` imports OSM XML, builds walk/drive graphs, snaps endpoints and routes by shortest distance. Windows uses `OfflineMaps.kt` for raster tile planning and has its own navigation search/UI. These are complementary capabilities. | For Android/Apple parity, extract the standalone graph, access rules, search and routing into an optional Kotlin module after fixtures cover one-way, foot access and disconnected routes. Keep raster tile storage/rendering, XML/file picker adapters and voice playback outside APRS protocol. Explicitly test offline operation and preserve the current limits around turn restrictions and rerouting. |

### Shared build and boundaries

Make the canonical core a Kotlin Multiplatform library that publishes a JVM/Android artifact and an Apple XCFramework. Keep pure policy in `commonMain`. Keep APRS-IS session behavior and Ktor in shared code unless a tested platform gap requires a byte-stream adapter. Export small, typed snapshots and commands to Swift. Keep maps, rendering, credentials, database/file I/O, location permissions, background lifecycle, device APIs and speech in app adapters. Version the public interfaces and pin all three apps to the same release after the branch reconciliation.

The current APRSERJi build compiles the pinned core sources directly with Kotlin/Native. This preserves the core's published JVM Gradle entry point while the Apple integration is proven. CI builds the framework, runs the common core tests on macOS, and compiles both app targets.

## Apple stack

| Need | Choice |
|---|---|
| App language | **Swift with SwiftUI** for iOS, iPadOS and macOS. **Kotlin Multiplatform** for the existing APRS engine. The Objective-C-compatible Kotlin/Native XCFramework gives Swift access to shared code. Direct C/C++ interop is available but would require a new engine or a separate library dependency. [SwiftUI](https://developer.apple.com/documentation/swiftui) · [Kotlin Apple frameworks](https://kotlinlang.org/docs/apple-framework.html) · [Swift C++ interop](https://www.swift.org/documentation/cxx-interop/) |
| Map and stations | A native `MKMapView` renders an OSM raster `MKTileOverlay` that replaces the default basemap. The picker offers pdeffenb and the public OpenStreetMap tile endpoint. [MKTileOverlay](https://developer.apple.com/documentation/mapkit/mktileoverlay) · [OpenStreetMap tile usage policy](https://operations.osmfoundation.org/policies/tiles/) |
| GPS, routing and speech | **Core Location** provides foreground position fixes and a local breadcrumb trail. Offline routing parity needs a shared regional OSM graph, with **AVSpeechSynthesizer** available for spoken prompts. [Core Location](https://developer.apple.com/documentation/corelocation) · [Speech synthesis](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/) |
| APRS-IS and TNCs | Reuse the Ktor APRS-IS client. **Network.framework** is available for native TCP endpoints if a platform adapter is needed. **Core Bluetooth** supports BLE TNC integrations with device-specific GATT services. Treat USB serial and classic Bluetooth radios as separate hardware compatibility tracks for iOS and macOS. [Ktor sockets](https://ktor.io/docs/server-sockets.html) · [NWConnection](https://developer.apple.com/documentation/network/nwconnection) · [Core Bluetooth](https://developer.apple.com/documentation/corebluetooth) |
| Durable chat | Use a SQLite adapter for per-account history and outbox transactions, and Keychain for APRS-IS passcodes if stored. Have the shared chat session own message delivery. [Keychain Services](https://developer.apple.com/documentation/security/keychain-services) |

The app now includes station reception, selectable OSM raster maps, foreground GPS following and two-way chat with a durable outbox. Apple supplies only the SQLite adapter; the schema, retry and ACK handling come from the same core revision as the Android and Windows clients. Offline regional search, walking and driving routes, and device radio adapters are future work.

## Shared APRS artwork

The pinned core owns assets/aprs-symbols: canonical SVGs, native PNG derivatives
and an integrity manifest. The app consumes these resources directly; see
shared/aprs-core/SHARED-ARTWORK.md before changing artwork. Platform UI and
application branding stay in their host repositories.
