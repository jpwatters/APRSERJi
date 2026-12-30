# Shared artwork

Use the pinned `shared/aprs-core/assets/aprs-symbols` resources for APRS map,
station-list and picker artwork. Edit canonical SVGs and regenerate native PNGs
in core; do not maintain local symbol tables. Keep SwiftUI/AppKit/UIKit code,
MapKit integration and application branding in this repository. Run the native
artwork tests and compile both Apple platforms when changing the integration.
