# Moving settings between Apple and Windows

APRSERJi uses the APRSERJ64 `settings.toml` schema. Its local file is in the APRSERJi folder in Application Support. The file and every export include the configured APRS-IS passcode in plaintext. On the first launch without a TOML file, APRSERJi copies the existing station passcode from Keychain when available. A station without a passcode uses the desktop receive-only value of `-1`.

- **Windows to Apple.** Close APRSERJ64 to flush its settings, then copy `settings.toml` to your Apple device. Disconnect APRSERJi and choose **Setup → Portable settings → Import settings.toml**.
- **Apple to Windows.** Choose **Setup → Portable settings → Export settings.toml**. Close APRSERJ64, back up its existing settings file, and replace it with the export.

The shared settings include the station and passcode, named APRS-IS servers and failover, map center, custom XYZ tiles and attribution, offline map controls, display and station preferences, beacon format and timing, compatible APRS objects and items, supported TCP modem profiles, weather and telemetry destinations, status, and CSV/GPX track logging. The Apple app lets you pick named servers in the connection panel and edit them in Setup. Custom online tile URLs follow Apple's network transport rules. Review imported ports and beaconing before connecting.

Fields without a matching implementation are retained for the next export. Examples include Windows serial device names and network adapter selections, Windows executable updater settings, and object fields Apple cannot generate, such as area geometry and per-object RF routing. Settings specific to Apple use the `aprserji` table. Logs, map tiles, station history, and other files transfer separately.
