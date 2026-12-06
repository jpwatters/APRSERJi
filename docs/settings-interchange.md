# Moving settings between Apple and Windows

Use APRSERJi 0.5.16 or later and an APRSERJ64 release with portable settings support.

- **Windows to Apple.** Close APRSERJ64 to flush its current settings. Copy its complete `settings.toml` to your Apple device. Disconnect APRSERJi from APRS-IS, then choose **Setup → Portable settings → Import settings.toml**. Review the imported connection, ports, and fixed coordinates before connecting. Imported software modem ports and beaconing start disabled on Apple.
- **Apple to Windows.** Choose **Setup → Portable settings → Export settings.toml**. Close APRSERJ64 and back up its existing `settings.toml` before replacing it with the export. Reopen APRSERJ64 and review the station settings. Enter your passcode separately or choose the passcode export option in APRSERJi if you intend to put it in the file.

The shared fields include the station login and server, connection startup preference, map center, supported tile presets, receive radius, display units and station options, fixed beacon coordinates and format, weather alerts, ANSRVR groups, offline cache budget, and common TCP software modem fields. APRSERJi stores its extra settings in the `aprserji` table. Apple uses its existing local settings store after import.

Existing Windows-only settings, named server and preset lists, serial ports, objects, custom tile URLs and extension tables are retained in the exported document. These settings remain editable on Windows. Apple converts its map-center radius from miles into the supported Windows range, retaining the original exact kilometer value when the converted radius is unchanged. Imported APRS-IS passcodes are held for the next login, and only a server-verified login stores the passcode in Keychain. Apple exports a receive-only passcode by default. Exported files can contain other credential fields from the original Windows configuration.

File formatting and comments may change. History, offline tile files, and other data are stored separately by each app.
