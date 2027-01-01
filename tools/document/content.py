"""Text of the APRSERJi document: summary of changes, project log, build notes, sources and file notes.

make-docs.sh fills in the version, date, commit and counts for each release through APRSERJI_DOC_* variables.
The summary (section 1) and the project log (section 2) are written by hand: NARRATIVE_VERSION is the release
they were last brought up to date for, and make-docs.sh says so when a newer release goes out without them.
"""
import os

NARRATIVE_VERSION = "0.5.31"
VERSION = os.environ.get("APRSERJI_DOC_VERSION", "0.5.17 (build 21)")
DATE = os.environ.get("APRSERJI_DOC_DATE", "December 6, 2026")
HEAD = os.environ.get("APRSERJI_DOC_HEAD", "10f876b")
BASE = "69c3586"
_COUNTS = os.environ.get("APRSERJI_DOC_COMMITS", "89 66 23 c225fc6").split()
CORE = os.environ.get("APRSERJI_DOC_CORE", "538a33c")

COVER_ROWS = [
    ("Project", "APRSERJi (fork of kj4dxk/APRSERJi)"),
    ("Repository", "github.com/jpwatters/APRSERJi"),
    ("Mac releases", "github.com/kc9kko/APRSERJi-MacOS (README, tour and Mac disk images)"),
    ("Local checkout", "~/src/APRSERJi"),
    ("Branch", "main"),
    ("Based on upstream", f"{BASE} — Use OSM tile presets and track foreground GPS on Apple"),
    ("Version", f"{VERSION}, signed with Developer ID and notarized"),
    ("Commits", f"{_COUNTS[0]} commits since upstream, {_COUNTS[3]} through {HEAD}: {_COUNTS[1]} by KC9KKO and "
                f"{_COUNTS[2]} by KJ4DXK, merged in with sync-upstream.sh (listed in section 3)"),
    ("Merged from KJ4DXK", "His 0.5.14–0.5.16 work on kj4dxk/APRSERJi (through d733b05), merged as 15d804f"),
    ("Shared core", f"aprs-core {CORE} (340a491 in 0.5.12)"),
    ("Platforms", "Mac (macOS 14+), iPhone and iPad (iOS 17+), Apple Watch (watchOS 10+)"),
    ("License", "AGPL-3.0 (README); KJ4DXK's original code and documentation also under CC BY-SA 3.0 "
                "(LICENSING.md); third-party terms kept"),
    ("Operator", "KC9KKO"),
    ("Date", DATE),
]

CONTENTS = [
    "1. Summary of changes from the original application",
    "2. Project log — the work, request by request",
    "3. Files and commits",
    "4. Building, running, releasing and testing",
    "5. Sources",
    "6. Driver listings — the Kotlin engine bridge, radio ports, the virtual radio and platform services "
    "(APRS-IS server checks, RF, SQLite, Keychain, notifications, GPS, NWS, map tiles, boundaries, callsign lookup, "
    "portable settings, Watch link)",
    "7. Application listings — the SwiftUI screens, the Apple Watch app, the build configuration and the "
    "build, release, sync and tour scripts",
]

CONTENTS_NOTE = (f"Every listing is the complete file as committed in {HEAD}, version {VERSION}. Files marked "
                 f"New are not in upstream commit {BASE}; files marked Changed differ from it. Files that came "
                 "from KJ4DXK's 0.5.14–0.5.16 work are marked (KJ4DXK) in section 3.")

# Section 1: (heading, intro or None, [bullets])
SUMMARY_INTRO = (
    "The original APRSERJi by KJ4DXK (github.com/kj4dxk/APRSERJi) shows APRS-IS stations on an OpenStreetMap "
    "map, records a local GPS breadcrumb trail, and provides two-way messaging with a durable outbox, all built "
    "on his shared Kotlin aprs-core engine. This fork adds the features below, including those of KJ4DXK's "
    "Windows APRSERJ64, many of them following KJ4ERJ's APRSISCE/32. The aprs-core engine is used as KJ4DXK "
    "publishes it, pinned as a submodule; the fork's engine-side code lives in the app's own Kotlin bridge. "
    "Version 0.5.17 also brings in KJ4DXK's own 0.5.14–0.5.16 work on APRSERJi, summarized under its own heading "
    "at the end of this section.")

SUMMARY = [
    ("Platforms", [
        "Mac, iPhone and iPad apps from one SwiftUI code base, plus a new Apple Watch companion app.",
        "The Mac app is signed with Developer ID, notarized by Apple and shipped as a disk image on GitHub Releases.",
        "The app name and version show in the Mac title bar, at the bottom of Setup and at the top of Map Settings.",
        "The app's releases link and its update check use jpwatters/APRSERJi's releases, the signed and notarized "
        "builds, so a copy of this fork is never pointed at another edition's builds.",
    ]),
    ("Networks and servers", [
        "APRS-IS servers are looked up for both IPv4 and IPv6, every address is tested at once (4 seconds at most), "
        "and only those that answer are used, IPv4 first. A network that is IPv4 only, has no IPv6 route, or "
        "silently blocks servers outside the country (a firewall's geofence) no longer leaves the app waiting.",
        "If a connection still stalls for 30 seconds, the addresses are tested again and the connection starts over; "
        "if none answer at all, every address is kept so the app recovers when the network returns.",
        "The CWOP weather upload connects over IPv4. Devices on the local network (TNCs, GPS feeds, the virtual "
        "radio) keep using whatever address they are given, IPv6 included.",
    ]),
    ("Map screen", [
        "The map fills the window. A floating bar shows the connection status, stations on the map, GPS and "
        "Follow buttons, the go-to/measure menu and a settings button.",
        "The settings panel holds the connection and passcode, tile source, layers, receive ranges, the View "
        "filter and Always show; the version line sits at its top. It scrolls when the screen is too short, and "
        "on an iPhone in portrait the keyboard now stays open for its text fields.",
        "Clicking a station opens an information bubble in the style of aprs.fi: time heard, comment, weather or "
        "movement, owner, path, PHG, distance and grid, with zoom, details, message and WHO-IS links.",
        "Callsign labels show on every marker by default and are drawn in black on the light map, even in dark mode.",
        "Stations whose markers would overlap become one blue group marker with their count; a click zooms in until "
        "they separate, and a right click (two-finger click) or press and hold lists them. Watched and selected "
        "stations are never grouped, and while GPS shows my location my own stations (any SSID) give way to it.",
        "Layers: paths of travel, dead reckoning, PHG circles, range rings, NWS warning areas, labels and nicknames, "
        "RF packet paths, direction-finding beams, radio horizons, ambiguity shading, multiline objects, satellite "
        "footprints and a NEXRAD radar overlay.",
        "Boundaries and roads: state and county lines, Interstates, US highways, state roads and county roads from "
        "the Census Bureau's TIGERweb online, or from imported TIGER/Line, GeoJSON or KML files offline.",
        "About this place: right-click (Mac) or press and hold (iPhone, iPad) for the state, county, township, "
        "town and nearby roads at that spot, with its coordinates and grid square.",
        "Go to a position, grid or callsign; measure distance and bearing; MultiTrack; and a credits line that "
        "keeps the OpenStreetMap attribution and, for 5 seconds at launch and every 5 minutes, adds “Brought to "
        "you by KJ4DXK and Programmed by KC9KKO, In memory of Lynn KJ4ERJ”.",
    ]),
    ("Receive ranges and view settings", [
        "Stations are received around the GPS fix, the last known fix and the map center, each with its own range "
        "(1–1000 miles, default 500); nearby points share one circle, and the app reconnects as you move.",
        "View filters: stations, weather, objects and items; moving only; hide digipeaters and gateways; APRS-IS "
        "or RF only; heard within minutes; within a distance.",
        "Always show: up to twelve callsigns fetched from anywhere through a buddy-list filter and marked in yellow.",
    ]),
    ("Stations, messages and bulletins", [
        "New Stations tab: searchable list of stations, weather stations, objects and items, with filters, sorting "
        "and a details page (position, grid, movement, weather, telemetry, path, PHG, packet count).",
        "Station detail buttons wrap onto extra rows on iPhone and iPad instead of squeezing their labels.",
        "A Settings tab holds the callsign, server, port, messaging and passcode, Save APRSERJi station profile and "
        "Import APRSIS32 station profile; the map's settings panel shows the same fields, and every other tab shows "
        "only Connect or Disconnect with the status.",
        "Importing a station profile while connected disconnects, loads the file and connects with it; it asks for "
        "the passcode instead when messaging is on and none is saved for that callsign.",
        "Messaging by the best route, radio only or APRS-IS only, with acknowledgments, retries, 300-character "
        "messages in numbered parts, notifications and an unread badge; email through the EMAIL-2 gateway.",
        "Bulletins tab: NWS alerts for your location, APRS bulletins heard in range, and ANSRVR announcement groups.",
    ]),
    ("Tools", [
        "Objects, items and scheduled bulletins (with frequency objects, multilines, kill and revive, QRU queries).",
        "Beacon journal, packet monitor with export, advertised frequencies, platforms (from the aprs.fi device "
        "identification database), RF DX, station history with GPX export and telemetry graphs.",
        "Satellites with SGP4 tracking and pass predictions, direction finding, digital-mode logs (FT8, JS8Call, "
        "JT65) and imported GPX/OpenStreetMap layers.",
        "On iPhone, Tools pages show one back button instead of two.",
    ]),
    ("Setup", [
        "Beaconing from GPS or a fixed position: fixed interval, GeniusBeaconing or SmartBeaconing; Mic-E, "
        "compressed, ambiguity, DAO precision and timestamp formats; any symbol with overlays.",
        "Status reports and the station's own telemetry channels.",
        "Radio ports: Dire Wolf, UZ7HO, AGWPE and network KISS TNCs on every device; serial, Bluetooth Classic "
        "and Bluetooth LE TNCs on the Mac; per-port digipeating and two-way IGate.",
        "GPS sources on the Mac: Location Services, serial or network NMEA, gpsd, with a satellite sky plot.",
        "Virtual radio for CAT programs: Kenwood TS-480 and Hamlib rigctld commands over TCP port 4532, from the "
        "same device ([::1] or 127.0.0.1) or from other computers on the local network over IPv6 or IPv4 "
        "(connections from outside the local network are refused), or on the Mac through a ~/cu.APRSERJi serial "
        "device, with APRSERJi's own commands: MP (zoom), MC (channels, next, previous, back), MF (transmit, "
        "tone, receive), MT (track), MZ (zoom to a station) and MB (beacon now, interval, SmartBeaconing).",
        "Channels typed in or imported from a CHIRP .csv export; on iPhone and iPad the screen stays on while the "
        "app is open, since CarPlay cannot show a custom map.",
        "Weather station (Tempest, a web address or file, Ultimeter) with weather reports and CWOP upload; "
        "automatic answers; local services (APRS-IS server, UDP input, syslog); offline maps; track logs; "
        "watched-station alerts; the FCC license database for WHO-IS; display settings.",
    ]),
    ("Apple Watch companion", [
        "Messages with dictated, scribbled, typed or quick replies; nearby stations with distance and a pointing "
        "arrow; a map around you with zoom buttons; beacon status and Beacon now.",
        "Data comes from APRSERJi on the iPhone over WatchConnectivity; commands sent while the iPhone is out of "
        "reach are queued.",
        "Beacon now works when APRSERJi isn't open on the iPhone: the Watch sends its own position and wakes the "
        "iPhone app in the background, which connects with the saved passcode, beacons, reports back and "
        "disconnects. The Watch keeps trying every 10 seconds for up to 5 minutes, shows its progress and the "
        "result, and has a Stop trying button.",
        "Pages go round in a circle; a strip along the right edge changes pages on any page, and the map shows "
        "the app version for 5 seconds each time it comes into view.",
    ]),
    ("Identity, storage and windows", [
        "Verified passcodes are kept in the Keychain (no re-prompt on a signed Mac build); the app connects by "
        "itself 15 seconds after launch when one is saved.",
        "The Mac window keeps its size and position; Window ▸ Reset Window Size returns it to normal.",
    ]),
    ("Engine bridge", [
        "AppleAprs.kt grows from the original session wrapper into the bridge for APRS-IS and RF stations, "
        "beacons, ports, IGate and digipeater, messaging routes, objects, services, weather, satellites and the "
        "virtual radio's position.",
        "New Kotlin files: PacketInsights, Ports, Services, Satellites, DeviceIds, Weather, Responder, Entities, "
        "Messaging, StationArchive and ServerAddresses, with unit tests. The shared core compiles straight from the "
        "pinned submodule.",
    ]),
    ("Building, releasing and documentation", [
        "Scripts: push.sh, release.sh, release-devid.sh, push+release.sh (proposes a version and a description), "
        "pushkko.sh and releasekko.sh (publish to kc9kko/APRSERJi-MacOS under the KC9KKO login), and "
        "install-iphone.command (iPhone, iPad and Apple Watch).",
        "tour.sh: a screenshot tour of every screen on the Mac, iPad, iPhone and Watch with demo data around Goose "
        "Lake Prairie State Natural Area, written to docs/tour with a web page and a checklist PDF that names the "
        "code behind each screen; the disk image carries the tour.",
        "README rewritten for the fork, with a screenshot tour of the Mac app.",
        "sync-upstream.sh merges KJ4DXK's changes and keeps the fork's identity: bundle ID com.kc9kko.APRSERJi, "
        "signing team 7Q943H255L, releases and update check on jpwatters/APRSERJi, the README's clone address, "
        "signing notes and releases link, and GitHub Actions for builds and tests only. It then builds and tests.",
        "The disk image and kc9kko/APRSERJi-MacOS carry Readme.PDF and architecture.pdf next to this document; "
        "refresh-dmg.sh rebuilds an already-released disk image with the current documents.",
        "make-docs.sh makes this document for each release (version, commits, file table and listings filled in), "
        "and Readme.PDF and architecture.pdf whenever their Markdown changes; the release scripts run it.",
    ]),
    ("Merged from KJ4DXK (0.5.24–0.5.25)", [
        "KJ4DXK took this fork's 0.5.20–0.5.23 work (Settings tab, station profiles, map groups, GPS and Auto "
        "connect switches, the seven-tab bar) into his edition, with the startup choices in StationStartup and the "
        "profile writer in StationProfileExport, each with tests.",
        "The shared APRS decoder picks up packet decoding fixes; station views keep telemetry and weather at the "
        "precision sent, including fractional humidity from Tempest sensors; the device list refreshes from the "
        "shared registry.",
    ]),
    ("Merged from KJ4DXK (0.5.19)", [
        "The APRS-IS passcode is kept in settings.toml (Application Support, readable only by the user) instead of "
        "the Keychain, so it travels with portable settings to APRSERJ64; an older Keychain passcode moves there.",
        "Portable settings also carry named APRS-IS servers and failover, routing, scheduled bulletins, custom map "
        "tiles with their credit, and offline map controls; a Servers menu beside the server picks a named one.",
    ]),
    ("Merged from KJ4DXK (0.5.14–0.5.16)", [
        "Portable settings: Setup exports and imports settings.toml to move a station's settings between "
        "APRSERJi and APRSERJ64 on Windows (TOMLKit), keeping Apple's preferences and Keychain.",
        "APRSIS32 station profiles: the callsign, APRS-IS server and fixed position, with altitude, load from an "
        "APRSIS32 station XML file.",
        "An optional receive-only regional feed, recent archived positions restored at startup, and local APRS "
        ".pos files as map layers, with callsign labels that adapt to the zoom.",
        "Offline maps download the visible area or a radius around the map center, nearest tiles first, using "
        "the shared core's tile planner and the providers' zoom limits.",
        "Setup search, message group shortcuts (HOTG and ANSRVR), the AEA PK-88 KISS startup, logging the "
        "selected station's track, resetting the station display, and an About and Software update page.",
        "The shared aprs-core moved from 340a491 to 538a33c: APRSIS32-compatible reply-acks, UTF-8 Greek text "
        "in messages, Mic-E precision and altitude fixes, .pos parsing and shared offline tile planning.",
        "CC BY-SA 3.0 for KJ4DXK's original code and documentation (LICENSING.md) and a GitHub Actions build of "
        "the Mac, iPhone and iPad apps.",
    ]),
]

# Section 2: the work, request by request: (title, text)
LOG = [
    ("APRSIS32 features and APRSERJ64 parity",
     "Station list, beaconing, alerts, weather and objects, Keychain passcodes, receive ranges, the station "
     "bubble and auto-connect came first, then GeniusBeaconing, software modems, bulletins, telemetry, map "
     "layers, offline maps and WHO-IS, then every APRSERJ64 feature: radio ports, IGate and digipeater, routed "
     "messaging, objects, services and map tools. Marked tested and pushed to jpwatters/APRSERJi."),
    ("Pushing and installing",
     "Scripts to push from Terminal, building into /Applications, Developer ID signing with Hardened Runtime "
     "and notarization (release-devid.sh), and distribution as a disk image through GitHub Releases."),
    ("README screenshot tour",
     "The README gained a captioned screenshot of each feature; the position in the screenshots was blurred. "
     "The feature branches were merged into main, and the ways to put the app on other people's iPhones and "
     "iPads were set out."),
    ("Readable map labels",
     "Callsign labels on every marker by default, later drawn in black so they read on the light map in dark mode."),
    ("Releases with one command",
     "release.sh bumps the version and build, builds and notarizes the disk image, commits, pushes, tags and "
     "posts the release."),
    ("Boundaries and roads",
     "State and county boundaries, Interstates, US highways, state and county roads, online from TIGERweb or "
     "imported and downloaded from census.gov. Repeated per-tile labels landed in the wrong county, so they were "
     "replaced with About this place (right-click or press and hold)."),
    ("CarPlay",
     "CarPlay can't show APRSERJi's own map, so instead the iPhone and iPad keep the screen on while the app "
     "is open, leaving the map in view in the car."),
    ("Virtual radio and CAT commands",
     "The Mac answers Kenwood TS-480 and Hamlib rigctld commands on [::1]:4532 and a ~/cu.APRSERJi serial "
     "device, checked with real network and serial tests. APRSERJi's own MP, MC, MF, MT, MZ and MB commands "
     "followed, with a channel list and CHIRP import, and the virtual radio on iPhone and iPad over the local "
     "network."),
    ("Keeping up with upstream",
     "Upstream was checked and found fully merged; KJ4DXK's line pointing Windows readers to APRSERJ64 was "
     "added to the README."),
    ("Showing the version",
     "Name and version in the Mac title bar, a version line at the bottom of Setup, and one at the top of Map "
     "Settings. On the iPhone that line came out blank inside the scrolling panel, so it moved above it."),
    ("Installing on iPhone, iPad and Watch",
     "install-iphone.command builds, installs and launches on every reachable iPhone and iPad, closing a copy "
     "that is still running, and installs the Watch app on the paired Watch, retrying when the Watch is asleep. "
     "Wireless pairing for the 12.9-inch iPad was explained."),
    ("Credits on the map",
     "The dedication to KJ4DXK, KC9KKO and Lynn KJ4ERJ appears beside the OpenStreetMap credit rather than "
     "replacing it, because OpenStreetMap's attribution guidelines ask for the credit to stay visible; it shows "
     "for 5 seconds at launch and every 5 minutes."),
    ("Publishing to kc9kko/APRSERJi-MacOS",
     "releasekko.sh posts the notarized disk image there (reusing an already-built one), and pushkko.sh "
     "publishes README.md and the tour in one commit, both without source code and under the KC9KKO GitHub "
     "login; release.sh and push.sh switch back to jpwatters."),
    ("push+release.sh",
     "Commits, pushes and releases to both repositories in order. Run without arguments, it proposes the next "
     "version and a description of the changes and asks before doing anything."),
    ("Apple Watch companion",
     "A Watch app for messages, nearby stations, a map and beaconing, fed by the iPhone. After testing on the "
     "Watch: the map stopped stealing page swipes, zoom buttons were added, a right-edge strip changes pages "
     "anywhere, the pages wrap around, and the map flashes the version."),
    ("Screenshot tour and checklist",
     "tour.sh runs a demo APRS-IS server with made-up stations at Goose Lake Prairie, walks every screen on the "
     "Mac and on iPhone, iPad and Watch simulators, saves JPEGs and writes docs/tour with a web page and a "
     "landscape checklist PDF (tour on the left with the source file and line numbers behind each screen, notes "
     "on the right). The tour found two iPhone layout problems, which were fixed."),
    ("The project document",
     "This document: the changes from the original application, the work request by request, files and commits, "
     "building and releasing, sources, and complete driver and application listings. It is saved in the "
     "project folder and the repository and travels on the disk image."),
    ("Watch Beacon now with the iPhone app closed",
     "A beacon pressed on the Watch waited until APRSERJi was opened on the iPhone. iOS can't bring an iPhone app "
     "to the front from the Watch, so the Watch now wakes it in the background, which beacons with the saved "
     "passcode and the Watch's position, and the Watch keeps trying until the iPhone answers."),
    ("Connecting on restricted networks",
     "On a network that only allows US servers, the Mac kept reconnecting: most rotate.aprs2.net servers never "
     "answered, and the app waited on them instead of moving on. Connections to internet servers went to IPv4, "
     "the servers are now tested first and only those that answer are used, and a stalled connection starts "
     "over after 30 seconds."),
    ("Virtual radio on the local network",
     "The Mac's virtual radio listens on the local network as well as its own loopback, over IPv6 and IPv4, and "
     "refuses connections from outside the local network; the same check applies on iPhone and iPad."),
    ("IPv6 servers",
     "APRS-IS servers reached over IPv6 are used too when they pass the same test, after those reached over IPv4."),
    ("README and architecture PDFs",
     "Readme.PDF and docs/architecture.pdf are made from the Markdown, put at the top of the disk image, and "
     "published side by side at the top of kc9kko/APRSERJi-MacOS by pushkko.sh."),
    ("Merging KJ4DXK's update",
     "KJ4DXK's 0.5.14–0.5.16 work came in through the new sync-upstream.sh, which keeps the fork's bundle ID, "
     "signing team, releases link and README notes, turns off his tag-triggered release job here, and builds and "
     "tests before anything is pushed. A copy of his README is kept locally, outside git."),
    ("Documents for every release",
     "make-docs.sh makes this document for each release, with the version, commits, file table and listings "
     "filled in, and Readme.PDF and architecture.pdf whenever their Markdown changes; release.sh, releasekko.sh "
     "and refresh-dmg.sh run it. --setup installs pandoc, reportlab, pypdf and the DejaVu fonts on the Mac."),
    ("iPhone settings panel fixes",
     "In portrait, tapping the Callsign line closed the keyboard at once: the panel swapped to a scrolling copy "
     "of itself as the keyboard took space, rebuilding the field. It now has one scroll view sized to its "
     "contents. The connection settings also no longer sit above the other tabs on iPhone and iPad."),
    ("Settings tab and station profiles",
     "The connection settings moved to a new Settings tab, with Save APRSERJi station profile above the APRSIS32 "
     "import; the profile is written in APRSIS32's format without the passcode and reads back with the import. "
     "The other tabs keep only Connect or Disconnect; the map's panel kept, then got back, the fields."),
    ("Grouping stations on the map",
     "Overlapping markers become a counted group: a click zooms in, a right click or press and hold lists the "
     "stations. A nearby station no longer vanishes under my location: with GPS on, other stations group with my "
     "location, and my own SSIDs give way to it, since MapKit always shows a count on a group marker."),
    ("Auto-connect and the import",
     "Auto-connect seemed gone on the Mac: KJ4DXK's edition remembers a deliberate Disconnect or import and skips "
     "auto-connect until the next Connect. The import button is now enabled while connected and ends by "
     "connecting, so it no longer leaves auto-connect off."),
    ("KJ4DXK's 0.5.19",
     "Merged with the fork's identity kept; by choice the passcode now lives in settings.toml as in his edition."),
    ("Seven tabs and remembered GPS (0.5.23)",
     "iPhone and iPad got their own tab bar so all seven tabs show instead of four and More; GPS and Auto connect "
     "switches sit beside Connect, and GPS turned on stays on across launches."),
    ("Apple TV (0.5.31)",
     "A tvOS target runs the shared core (now built with tvOS slices) and the shared connection model with its "
     "own screens for the Siri Remote: map, stations, messages, bulletins and settings. The iPhone, iPad and Mac "
     "screens are fenced out of the tvOS build; data types they share with it stay in. It has a layered Apple TV "
     "icon and Top Shelf images, and install-iphone.command installs it on paired Apple TVs."),
    ("Widgets, Apple HomeView and Siri (0.5.30)",
     "Apple HomeView takes no third-party apps but shows a connected iPhone's or iPad's small widgets, so the "
     "iPhone app gained status, nearby-station and message widgets fed through an app group from the same "
     "snapshot the Watch gets, and App Intents for Siri and Shortcuts: beacon now, send a message, read new "
     "messages and nearby stations."),
    ("Running in the background on iPhone and iPad (0.5.29)",
     "iOS suspends the app seconds after the screen locks or another app comes forward, so the APRS-IS "
     "connection stopped. Run in background and Keep running when locked (Settings tab) keep it going with a "
     "low-power location stream under the location background mode; a lock is told from an app switch by the "
     "device's data protection. The About links' Visit and Share also respond only to their own tap now."),
    ("Shared core a55d8c6 and canonical symbol artwork (0.5.29)",
     "The shared core moved to a55d8c6, which owns the APRS symbol artwork (SVG and PNG) and the device and "
     "server catalogs, and no longer counts APRS-IS q paths as heard on the local radio. KJ4DXK's Apple change "
     "draws every symbol from that artwork; it was merged with this fork's identity and QRZ Keychain kept."),
    ("Send email or iMessage (0.5.27–0.5.28)",
     "Tools' Send email gained a Send by menu: APRS email through the EMAIL-2 gateway as before, or this "
     "device's Messages (iMessage) or Mail, which open with the text filled in. In 0.5.28 those two open even "
     "before anything is entered; the To line picks from Contacts, suggests people as you type (Contacts access "
     "is asked for when the screen opens), lists recent addresses, and looks up a typed callsign's email on "
     "QRZ.com with the user's QRZ login, kept in the Keychain."),
    ("Searches that stay in view, with wildcards (0.5.26)",
     "On iPhone and iPad the search fields (Stations, Packet monitor, Station history, Platforms, Symbol picker) "
     "hid until a list was pulled down; they now stay in view, and every one takes * and ? wildcards. Platforms "
     "also lists stations from the last day's archive, so it is not empty after a restart."),
    ("KJ4DXK's 0.5.24 and 0.5.25",
     "His edition now carries this fork's controls, so the merge for 0.5.25 took his files with the identity kept."),
    ("Releases",
     "0.2.0 through 0.5.13, 0.5.17, 0.5.18, 0.5.20 through 0.5.23, 0.5.25 through 0.5.31 on jpwatters/APRSERJi; 0.5.10 onward also on kc9kko/APRSERJi-MacOS "
     "(0.5.14–0.5.16 are KJ4DXK's releases). 0.5.12 is the first disk image with the tour; 0.5.17 adds "
     "Readme.PDF and architecture.pdf and KJ4DXK's merge; 0.5.18 is the first with its documents made by "
     "make-docs.sh; 0.5.20 adds the Settings tab, station profiles, map groups and KJ4DXK's 0.5.19 (0.5.19 is "
     "his release); 0.5.21 puts the fields back in the map panel and lets my own stations give way to my location; 0.5.22 imports a station profile while connected; 0.5.23 shows all seven tabs; 0.5.25 merges KJ4DXK's 0.5.24 and "
     "0.5.25 (his releases); 0.5.26 keeps searches in view and adds wildcards; 0.5.27 adds Messages and Mail to Send email; 0.5.28 picks the recipient from Contacts or QRZ.com; 0.5.29 can keep running when locked; 0.5.30 adds widgets (also on Apple HomeView) and Siri actions; 0.5.31 adds the Apple TV app."),
]

FILE_NOTES = {
    "App/APRSERJiApp.swift": "App entry, connection model, map tab, settings panel, remote commands, credits",
    "App/AprsDisplay.swift": "APRS symbols, units and geodesy helpers",
    "App/BeaconView.swift": "Beacon settings and the link to the engine's beacon",
    "App/BulletinsView.swift": "NWS alerts, APRS bulletins, ANSRVR",
    "App/CatRig.swift": "Virtual radio: Kenwood/Hamlib/M commands, TCP and pty",
    "App/Channels.swift": "Channel list and CHIRP import",
    "App/ChatView.swift": "Conversations, routes, delivery status",
    "App/Discovery.swift": "Finds network KISS TNCs (Bonjour)",
    "App/GPSTracker.swift": "Core Location and external GPS fixes",
    "App/Lookup/CallsignLookup.swift": "WHO-IS lookups (callook.info, HamDB)",
    "App/Lookup/FCCDatabase.swift": "FCC amateur license database",
    "App/MacPorts.swift": "Mac serial, Bluetooth Classic and LE TNCs",
    "App/MainWindow.swift": "Mac window size, position and title",
    "App/MapExtras.swift": "Bearings, digital-mode spots, imported layers",
    "App/MessageNotifier.swift": "Message notifications and badge",
    "App/MultiTrackView.swift": "MultiTrack maps",
    "App/NWSWarnings.swift": "NWS alerts and warning areas",
    "App/OSMMap.swift": "MapKit map, markers, labels, layers",
    "App/PasscodeKeychain.swift": "Verified passcodes in the Keychain",
    "App/PlaceInfo.swift": "About this place lookups",
    "App/PortsView.swift": "Radio ports settings",
    "App/ReferenceLayers.swift": "Boundaries and roads: TIGERweb, import, parsers",
    "App/ReportsView.swift": "Status, telemetry, objects, bulletins",
    "App/SetupView.swift": "Setup tab",
    "App/StationCallout.swift": "Station information bubble",
    "App/StationInputs.swift": "Weather station, services, GPS source",
    "App/StationListView.swift": "Station list and details",
    "App/SymbolPicker.swift": "APRS symbol picker",
    "App/TileCache.swift": "Offline tile cache and preloader",
    "App/ToolsView.swift": "Tools tab and its pages",
    "App/Tour.swift": "Screenshot tour mode",
    "App/TrackLogger.swift": "Track logs and watched-station alerts",
    "App/ViewFilter.swift": "View filter and always-show list",
    "App/WatchCompanion.swift": "iPhone side of the Watch link",
    "README.md": "Fork documentation",
    "Watch/APRSERJiWatchApp.swift": "Watch app, circular pages, edge strip",
    "Watch/BeaconPage.swift": "Watch beacon page",
    "Watch/MapPage.swift": "Watch map, zoom, version flash",
    "Watch/MessagesPage.swift": "Watch messages and replies",
    "Watch/StationsPage.swift": "Watch nearby stations",
    "Watch/WatchStore.swift": "Watch end of the link",
    "Watch/WatchTour.swift": "Watch tour mode and demo data",
    "WatchShared/WatchSnapshot.swift": "Data shared by iPhone and Watch",
    "install-iphone.command": "Install on iPhone, iPad and Watch",
    "project.yml": "Targets, signing, entitlements, Watch app",
    "push+release.sh": "Commit, push and release everywhere",
    "push.sh": "Commit and push to jpwatters/APRSERJi",
    "pushkko.sh": "README and tour to kc9kko/APRSERJi-MacOS",
    "release-devid.sh": "Developer ID build, notarized disk image",
    "release.sh": "Version bump and GitHub release",
    "releasekko.sh": "Disk image release on kc9kko/APRSERJi-MacOS",
    "src/appleMain/kotlin/org/aprserji/AppleAprs.kt": "Engine bridge for the Swift app",
    "src/appleMain/kotlin/org/aprserji/AppleChatSql.kt": "SQLite access for the chat store",
    "src/appleMain/kotlin/org/aprserji/AppleNative.kt": "Native helpers (sockets, time)",
    "src/appleMain/kotlin/org/aprserji/DeviceIds.kt": "aprs-deviceid platform identification",
    "src/appleMain/kotlin/org/aprserji/Entities.kt": "Objects and items you send",
    "src/appleMain/kotlin/org/aprserji/Messaging.kt": "Message routing over APRS-IS and RF",
    "src/appleMain/kotlin/org/aprserji/PacketInsights.kt": "Kinds, weather, telemetry, tracks, PHG",
    "src/appleMain/kotlin/org/aprserji/Ports.kt": "Radio port links and routing",
    "src/appleMain/kotlin/org/aprserji/Responder.kt": "Automatic answers and away message",
    "src/appleMain/kotlin/org/aprserji/Satellites.kt": "SGP4 satellite tracking",
    "src/appleMain/kotlin/org/aprserji/Services.kt": "Local APRS-IS server, UDP, syslog",
    "src/appleMain/kotlin/org/aprserji/StationArchive.kt": "Station history archive",
    "src/appleMain/kotlin/org/aprserji/Weather.kt": "Weather station inputs and reports",
    "src/appleTest/kotlin/org/aprserji/EngineFeaturesTest.kt": "Unit tests",
    "src/appleTest/kotlin/org/aprserji/PacketInsightsTest.kt": "Unit tests",
    "tour.sh": "Screenshot tour on Mac and simulators",
    "tour/publish-kko.py": "Publishes README and tour in one commit",
    "tour/readme-links.py": "README links made absolute",
    "tour/tour-checklist.py": "Tour checklist PDF",
    "tour/tour-docs.py": "Tour README, web page, README section",
    "tour/tour-server.py": "Demo APRS-IS server for the tour",
    ".github/workflows/apple.yml": "GitHub Actions build and tests; releases off here (KJ4DXK)",
    ".gitignore": "Ignored build output and Python caches",
    "App/LegacyStationProfile.swift": "APRSIS32 station XML import (KJ4DXK)",
    "App/PortableSettings.swift": "settings.toml export and import (KJ4DXK)",
    "App/PortableSettingsView.swift": "Portable settings in Setup (KJ4DXK)",
    "App/ReleaseView.swift": "About and Software update page (KJ4DXK)",
    "App/TOMLKit-LICENSE.txt": "TOMLKit and toml++ license notice (KJ4DXK)",
    "LICENSE-ORIGINAL-CC-BY-SA-3.0.txt": "CC BY-SA 3.0 license text (KJ4DXK)",
    "LICENSING.md": "Licensing of original and third-party parts (KJ4DXK)",
    "Readme.PDF": "The README as a PDF",
    "Tests/PortableSettingsTests.swift": "Portable settings tests (KJ4DXK)",
    "Watch/WatchLocator.swift": "One position fix on the Watch for Beacon now",
    "refresh-dmg.sh": "Rebuild a released disk image with current documents",
    "shared/aprs-core": f"Shared engine submodule, {CORE}",
    "src/appleMain/kotlin/org/aprserji/ApplePositionFiles.kt": "Local .pos position layers (KJ4DXK)",
    "src/appleMain/kotlin/org/aprserji/AppleTileCoverage.kt": "Offline tile coverage planning (KJ4DXK)",
    "src/appleMain/kotlin/org/aprserji/ServerAddresses.kt": "APRS-IS server lookup and answer test",
    "src/appleTest/kotlin/org/aprserji/ServerAddressesTest.kt": "Unit tests",
    "sync-upstream.sh": "Merge KJ4DXK's changes, keep the fork's identity",
    "make-docs.sh": "Makes APRSERJi.pdf, Readme.PDF and architecture.pdf",
    "tools/docs/md2pdf.py": "Markdown to a paged PDF (pandoc and Chrome)",
    "tools/docs/style.css": "Print style for the Markdown PDFs",
    "tools/document/content.py": "This document's text: summary, log, notes",
    "tools/document/make_aprserji_pdf.py": "Builds this document",
    "tools/document/old_sources.py": "This document's first sources",
}

# Longer descriptions shown over each listing.
LISTING_NOTES = {
    "src/appleMain/kotlin/org/aprserji/AppleAprs.kt": "Swift-facing engine bridge: APRS-IS and RF stations, alerts, beacons (fixed interval, GeniusBeaconing, SmartBeaconing), radio ports, IGate and digipeater, messaging routes, objects, services, weather, satellites and the packet log.",
    "src/appleMain/kotlin/org/aprserji/AppleChatSql.kt": "SQLite statements behind aprs-core's chat store and outbox.",
    "src/appleMain/kotlin/org/aprserji/AppleNative.kt": "Small native helpers the bridge needs on Apple platforms.",
    "src/appleMain/kotlin/org/aprserji/DeviceIds.kt": "Identifies the radio or software behind each station from its destination call or Mic-E type, using the aprs-deviceid database.",
    "src/appleMain/kotlin/org/aprserji/Entities.kt": "Objects and items the station publishes: positions, frequency objects, multilines, kill and revive.",
    "src/appleMain/kotlin/org/aprserji/Messaging.kt": "Chooses the route for each message: the radio when the station was heard there recently, otherwise APRS-IS.",
    "src/appleMain/kotlin/org/aprserji/PacketInsights.kt": "Packet bookkeeping: station kinds, weather, telemetry, bulletins, tracks, PHG coverage and dead reckoning.",
    "src/appleMain/kotlin/org/aprserji/Ports.kt": "Radio port links (KISS-TCP, AGWPE, TNC2 text and external byte links) with digipeating and IGate rules.",
    "src/appleMain/kotlin/org/aprserji/Responder.kt": "Answers standard APRS queries, sends the away message and serves QRU objects.",
    "src/appleMain/kotlin/org/aprserji/Satellites.kt": "Two-line elements and SGP4 propagation for satellite positions, footprints and passes.",
    "src/appleMain/kotlin/org/aprserji/Services.kt": "A local APRS-IS server for other programs, UDP packet input, syslog copies and network GPS lines.",
    "src/appleMain/kotlin/org/aprserji/StationArchive.kt": "On-device history of stations, tracks and telemetry, with retention.",
    "src/appleMain/kotlin/org/aprserji/Weather.kt": "Weather station inputs (Tempest, wxnow.txt, Ultimeter) and weather reports and CWOP uploads.",
    "src/appleTest/kotlin/org/aprserji/EngineFeaturesTest.kt": "Unit tests for the bridge's engine features.",
    "src/appleTest/kotlin/org/aprserji/PacketInsightsTest.kt": "Unit tests for packet bookkeeping.",
    "src/appleMain/kotlin/org/aprserji/ServerAddresses.kt": "Looks up APRS-IS servers for IPv4 and IPv6, tests every address at once and keeps those that answer, IPv4 first, so blocked or unreachable servers are never waited on.",
    "src/appleMain/kotlin/org/aprserji/ApplePositionFiles.kt": "Reads local APRS .pos files into map layers (from KJ4DXK).",
    "src/appleMain/kotlin/org/aprserji/AppleTileCoverage.kt": "Plans which offline tiles cover an area or radius, nearest first (from KJ4DXK).",
    "src/appleTest/kotlin/org/aprserji/ServerAddressesTest.kt": "Unit tests for the server lookup and answer test.",
    "App/PortableSettings.swift": "Reads and writes settings.toml shared with APRSERJ64 on Windows (from KJ4DXK).",
    "App/LegacyStationProfile.swift": "Imports the station, server and fixed position from an APRSIS32 station XML file (from KJ4DXK).",
    "Watch/WatchLocator.swift": "Gets one recent position from the Watch for Beacon now, giving up after a few seconds.",
}

DRIVER_FILES = [
    "src/appleMain/kotlin/org/aprserji/AppleAprs.kt",
    "src/appleMain/kotlin/org/aprserji/ServerAddresses.kt",
    "src/appleMain/kotlin/org/aprserji/PacketInsights.kt",
    "src/appleMain/kotlin/org/aprserji/Ports.kt",
    "src/appleMain/kotlin/org/aprserji/Messaging.kt",
    "src/appleMain/kotlin/org/aprserji/Entities.kt",
    "src/appleMain/kotlin/org/aprserji/Responder.kt",
    "src/appleMain/kotlin/org/aprserji/Services.kt",
    "src/appleMain/kotlin/org/aprserji/Weather.kt",
    "src/appleMain/kotlin/org/aprserji/Satellites.kt",
    "src/appleMain/kotlin/org/aprserji/StationArchive.kt",
    "src/appleMain/kotlin/org/aprserji/DeviceIds.kt",
    "src/appleMain/kotlin/org/aprserji/ApplePositionFiles.kt",
    "src/appleMain/kotlin/org/aprserji/AppleTileCoverage.kt",
    "src/appleMain/kotlin/org/aprserji/AppleChatSql.kt",
    "src/appleMain/kotlin/org/aprserji/AppleNative.kt",
    "App/MacPorts.swift",
    "App/Discovery.swift",
    "App/CatRig.swift",
    "App/GPSTracker.swift",
    "App/PasscodeKeychain.swift",
    "App/MessageNotifier.swift",
    "App/NWSWarnings.swift",
    "App/TileCache.swift",
    "App/ReferenceLayers.swift",
    "App/PlaceInfo.swift",
    "App/MapExtras.swift",
    "App/Lookup/CallsignLookup.swift",
    "App/Lookup/FCCDatabase.swift",
    "App/PortableSettings.swift",
    "App/LegacyStationProfile.swift",
    "App/WatchCompanion.swift",
    "WatchShared/WatchSnapshot.swift",
    "Watch/WatchStore.swift",
    "Watch/WatchLocator.swift",
    "src/appleTest/kotlin/org/aprserji/EngineFeaturesTest.kt",
    "src/appleTest/kotlin/org/aprserji/PacketInsightsTest.kt",
    "src/appleTest/kotlin/org/aprserji/ServerAddressesTest.kt",
    "Tests/PortableSettingsTests.swift",
]

APP_FILES = [
    "App/APRSERJiApp.swift",
    "App/AprsDisplay.swift",
    "App/OSMMap.swift",
    "App/StationCallout.swift",
    "App/ViewFilter.swift",
    "App/StationListView.swift",
    "App/ChatView.swift",
    "App/BulletinsView.swift",
    "App/SetupView.swift",
    "App/PortableSettingsView.swift",
    "App/BeaconView.swift",
    "App/SymbolPicker.swift",
    "App/ReportsView.swift",
    "App/PortsView.swift",
    "App/StationInputs.swift",
    "App/Channels.swift",
    "App/TrackLogger.swift",
    "App/ToolsView.swift",
    "App/MultiTrackView.swift",
    "App/MainWindow.swift",
    "App/ReleaseView.swift",
    "App/Tour.swift",
    "Watch/APRSERJiWatchApp.swift",
    "Watch/MessagesPage.swift",
    "Watch/StationsPage.swift",
    "Watch/MapPage.swift",
    "Watch/BeaconPage.swift",
    "Watch/WatchTour.swift",
    "project.yml",
    ".github/workflows/apple.yml",
    "push.sh",
    "release.sh",
    "release-devid.sh",
    "push+release.sh",
    "pushkko.sh",
    "releasekko.sh",
    "refresh-dmg.sh",
    "sync-upstream.sh",
    "make-docs.sh",
    "tools/docs/md2pdf.py",
    "tools/document/make_aprserji_pdf.py",
    "install-iphone.command",
    "tour.sh",
    "tour/tour-server.py",
    "tour/tour-docs.py",
    "tour/tour-checklist.py",
    "tour/publish-kko.py",
    "tour/readme-links.py",
]

PREREQS = [
    ("Tool", "Required", "Installed"),
    ("Xcode", "26.4 or later", "27.2 (27B52)"),
    ("JDK", "17 or later", "JBR 21"),
    ("XcodeGen", "any current", "/opt/homebrew/bin/xcodegen"),
    ("Gradle", "wrapper", "8.14.5 (Kotlin 2.4.20)"),
    ("GitHub CLI", "for releases", "gh, signed in as jpwatters and KC9KKO"),
    ("Python 3", "for tour.sh", "with reportlab and Pillow for the checklist PDF"),
]

GET_CODE = """cd ~/src
git clone --recurse-submodules git@github.com:jpwatters/APRSERJi.git
cd APRSERJi
git remote add upstream https://github.com/kj4dxk/APRSERJi.git
./sync-upstream.sh    # later: merge KJ4DXK's changes, keep the fork's identity, build and test"""

BUILD = """./gradlew macosArm64Test assembleAprsCoreReleaseXCFramework
xcodegen generate
open APRSERJi.xcodeproj"""

BUILD_NOTE = ("Run the APRSERJi-macOS scheme on My Mac, APRSERJi-iOS on a simulator or device (it carries the "
              "Watch app), or APRSERJi-Watch on a paired Watch. Re-run xcodegen generate whenever files are added, "
              "and the Gradle step whenever Kotlin code changes.")

SCRIPTS = [
    ("Script", "What it does"),
    ("./push.sh \"message\"", "Commits all changes (after a yes) and pushes the branch and tags to jpwatters/APRSERJi."),
    ("./release.sh 0.5.18", "Sets the version, bumps the build, builds, signs and notarizes the disk image, commits, pushes, tags and posts the release on jpwatters/APRSERJi."),
    ("./pushkko.sh", "Publishes README.md, Readme.PDF, architecture.pdf and docs/tour to kc9kko/APRSERJi-MacOS in one commit, under the KC9KKO login."),
    ("./releasekko.sh 0.5.18", "Posts the disk image on kc9kko/APRSERJi-MacOS (reusing an already-built version)."),
    ("./push+release.sh", "All four in order; with no arguments it proposes a version and a description and asks first."),
    ("./sync-upstream.sh", "Merges KJ4DXK's changes, puts back the fork's identity, updates the shared core, and builds and tests; then ./push.sh."),
    ("./make-docs.sh", "Makes APRSERJi.pdf for the version in project.yml, and Readme.PDF and architecture.pdf when their Markdown changed; release.sh, releasekko.sh and refresh-dmg.sh run it. --setup installs pandoc, reportlab, pypdf and the DejaVu fonts."),
    ("./refresh-dmg.sh 0.5.17", "Rebuilds an already-released disk image with the current documents and tour, notarizes it and replaces it on both release pages."),
    ("./install-iphone.command", "Builds and installs on every reachable iPhone and iPad (restarting a running copy) and on the paired Apple Watch."),
    ("./tour.sh", "Screenshot tour on the Mac and the iPhone, iPad and Watch simulators; writes docs/tour and the checklist PDF."),
]

VERIFY = [
    "Login: Enable sending, the passcode and Connect; the server line reads logresp KC9KKO verified.",
    "Beacon: choose a source and timing, then Beacon now; confirm KC9KKO on aprs.fi.",
    "Radio: start Dire Wolf and add a network port (127.0.0.1, 8001, KISS); RF stations appear.",
    "Virtual radio: in WSJT-X choose Hamlib NET rigctl at [::1]:4532; send MP=01; and the map zooms in. From "
    "another computer, use the Mac's address and port 4532.",
    "Restricted networks: set Server to a blocked address and Backup servers to noam.aprs2.net; the app still "
    "reaches Verified, on the backup.",
    "Boundaries: turn on counties and Interstates in Layers; right-click a spot for About this place.",
    "Watch: install with install-iphone.command; Messages, Nearby, Map and Beacon fill from the iPhone. With the "
    "iPhone app in the background, Beacon now still reports Beacon sent and the beacon shows on aprs.fi.",
    "Portable settings: Setup → Portable settings exports settings.toml; importing it back restores the station.",
    "Tour: ./tour.sh mac; docs/tour/mac fills with screenshots and docs/tour/README.md is rewritten.",
    "Releases: the disk image opens with APRSERJi, Applications, APRSERJi.pdf, Readme.PDF, architecture.pdf and "
    "an APRSERJi Tour folder.",
]

LIMITS = [
    "Beaconing, GPS and the virtual radio run only while the app is open; on iPhone and iPad they stop in the background.",
    "The Watch has no APRS-IS connection of its own. Beacon now can wake APRSERJi in the background, but not an "
    "app swiped away in the iPhone's app switcher; messages, stations and the map need the iPhone app running.",
    "A network that blocks APRS-IS port 14580 entirely leaves no server to answer; use a server on another port.",
    "Serial, Bluetooth and external GPS ports are Mac-only; iPhone and iPad use network TNCs.",
    "NWS alerts, WHO-IS and boundaries and roads cover the United States only; area preloading uses the pdeffenb tile server.",
    "aprs-core keeps at most 2,000 stations; changing the receive areas reconnects, which empties the list until stations transmit again.",
]

NEW_SOURCES = [
    ("APRSERJ64 — Windows edition (KJ4DXK)", "https://github.com/kj4dxk/APRSERJ64",
     "Feature set matched in this fork: radio ports, IGate and digipeater, routed messaging, objects, services and map tools."),
    ("APRSERJa — Android edition (KJ4DXK)", "https://github.com/kj4dxk/APRSERJa",
     "Sister app on the same aprs-core engine."),
    ("SmartBeaconing (HamHUD)", "http://www.hamhud.net/hh2/smartbeacon.html",
     "Speed-based rates and corner pegging used by the SmartBeaconing mode."),
    ("aprs-deviceid", "https://github.com/aprsorg/aprs-deviceid",
     "Device identification database behind Platforms (© OH7LZB, CC BY-SA 2.0)."),
    ("CelesTrak", "https://celestrak.org",
     "Amateur satellite two-line elements for satellite tracking."),
    ("Iowa Environmental Mesonet — NEXRAD tiles", "https://mesonet.agron.iastate.edu/ogc/",
     "Composite radar tiles for the weather radar overlay."),
    ("WeatherFlow Tempest API", "https://weatherflow.github.io/Tempest/api/",
     "Local broadcasts and cloud readings from a Tempest weather station."),
    ("Citizen Weather Observer Program (CWOP)", "http://www.wxqa.com",
     "Where the weather station's readings are uploaded."),
    ("U.S. Census Bureau — TIGERweb", "https://tigerweb.geo.census.gov/",
     "Map service for state and county boundaries and roads, and the About this place lookups."),
    ("U.S. Census Bureau — TIGER/Line shapefiles", "https://www.census.gov/geographies/mapping-files/time-series/geo/tiger-line-file.html",
     "Roads and boundaries imported or downloaded for offline use, sorted by route type."),
    ("U.S. Census Bureau — cartographic boundary files", "https://www.census.gov/geographies/mapping-files/time-series/geo/cartographic-boundary.html",
     "Simplified national state and county lines for offline boundaries."),
    ("Hamlib — rigctld", "https://hamlib.sourceforge.net/html/rigctld.1.html",
     "The rig-control protocol the virtual radio answers for WSJT-X, loggers and trackers."),
    ("CHIRP", "https://chirpmyradio.com",
     "Radio programming software whose .csv export the channel list imports."),
    ("OpenStreetMap attribution guidelines", "https://wiki.osmfoundation.org/wiki/Licence/Attribution_Guidelines",
     "Why the OpenStreetMap credit stays on the map while the dedication is shown."),
    ("Apple — Notarizing macOS software", "https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution",
     "notarytool submission and stapling used by release-devid.sh."),
    ("Apple — Developer ID", "https://developer.apple.com/developer-id/",
     "Signing the Mac app and disk image for distribution outside the App Store."),
    ("Apple — Hardened Runtime", "https://developer.apple.com/documentation/security/hardened-runtime",
     "Required for notarization; the location entitlement lets Core Location work under it."),
    ("Apple — WatchConnectivity", "https://developer.apple.com/documentation/watchconnectivity",
     "Application context, messages and user-info transfers between the iPhone and the Watch."),
    ("Apple — MapKit for SwiftUI (Map)", "https://developer.apple.com/documentation/mapkit/map",
     "The Watch map, its camera position and annotations."),
    ("Apple — Running your app on devices", "https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices",
     "Developer Mode and installing on an iPhone, iPad or Watch."),
    ("GitHub CLI manual", "https://cli.github.com/manual/",
     "gh auth, gh release create and account switching used by the release scripts."),
    ("GitHub REST API — Git database", "https://docs.github.com/en/rest/git",
     "Blobs, trees, commits and refs used by pushkko.sh to publish the tour in one commit."),
    ("Goose Lake Prairie State Natural Area", "https://en.wikipedia.org/wiki/Goose_Lake_Prairie_State_Natural_Area",
     "Public location (41.36750°N 88.29722°W) used for the tour's demo stations."),
    ("aprs2.net — the APRS-IS Tier 2 network", "https://www.aprs2.net",
     "The rotate.aprs2.net and noam.aprs2.net server rotations whose addresses the app tests before connecting."),
    ("RFC 1918 — Private IPv4 addresses", "https://www.rfc-editor.org/rfc/rfc1918",
     "The private ranges the virtual radio accepts as the local network."),
    ("RFC 4193 — Unique local IPv6 addresses", "https://www.rfc-editor.org/rfc/rfc4193",
     "Local IPv6 addresses (fc00::/7) the virtual radio accepts."),
    ("RFC 4291 — IPv6 addressing", "https://www.rfc-editor.org/rfc/rfc4291",
     "Link-local and IPv4-mapped addresses, which the server lookup leaves out."),
    ("Apple — Network framework NWListener", "https://developer.apple.com/documentation/network/nwlistener",
     "The listener behind the virtual radio's TCP port."),
    ("Apple — CLLocationManager.requestLocation()", "https://developer.apple.com/documentation/corelocation/cllocationmanager/requestlocation()",
     "The one-time position the Watch sends with Beacon now."),
    ("Apple — Background tasks (beginBackgroundTask)", "https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)",
     "The extra time the iPhone app asks for while it beacons in the background."),
    ("Moving settings between Apple and Windows (KJ4DXK)", "https://github.com/kj4dxk/APRSERJi/blob/main/docs/settings-interchange.md",
     "How settings.toml moves a station between APRSERJi and APRSERJ64."),
    ("TOMLKit", "https://github.com/LebJe/TOMLKit",
     "Swift TOML library (built on toml++) used for portable settings."),
    ("Creative Commons Attribution-ShareAlike 3.0", "https://creativecommons.org/licenses/by-sa/3.0/",
     "The license KJ4DXK applies to his original code and documentation."),
    ("ReportLab", "https://www.reportlab.com/opensource/",
     "PDF library used for the tour checklist and this document."),
    ("Pillow", "https://python-pillow.org",
     "Image library used to size the screenshots for print."),
]
