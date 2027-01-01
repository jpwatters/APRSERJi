#if !os(tvOS)  // Not part of the Apple TV app (TVApp.swift has its own screens).
import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum ReleasePage: String, Identifiable {
    case updates, about
    var id: Self { self }
}

struct ReleaseView: View {
    let page: ReleasePage
    @Environment(\.dismiss) private var dismiss
    @State private var status = "Checking GitHub…"
    @State private var releaseURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(AppInfo.versionLine).textSelection(.enabled) }
                if page == .updates {
                    Section {
                        Text(status)
                        if let releaseURL { Link("Open release", destination: releaseURL) }
                    }
                } else {
                    Section {
                        Text("By KJ4DXK and JP Watters (KC9KKO), in memory of Lynn Deffenbaugh (KJ4ERJ).")
                    }
                }
                Section("Project links") {
                    projectLink("GitHub releases", AppInfo.releasesURL)
                    projectLink("Source code and user guide", URL(string: "https://github.com/kj4dxk/APRSERJi")!)
                    projectLink("JP Watters’ Apple fork", URL(string: "https://github.com/kc9kko/APRSERJi-MacOS/releases")!)
                    projectLink("APRSERJ64 for Windows", URL(string: "https://github.com/kj4dxk/APRSERJ64")!)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(page == .about ? "About APRSERJi" : "Software update")
            .toolbar { Button("Done") { dismiss() } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
        .task {
            if page == .updates { await checkForUpdates() }
        }
    }

    private func projectLink(_ title: String, _ url: URL) -> some View {
        LabeledContent {
            HStack {
                // Borderless, so on iPhone and iPad a tap in the row opens only the control tapped (in a Form,
                // a row of plain buttons acts as one button that fires them all).
                Link("Visit", destination: url).accessibilityLabel("Visit \(title)")
                    .buttonStyle(.borderless)
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Share \(title)")
                Button {
                    #if os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    #else
                    UIPasteboard.general.string = url.absoluteString
                    #endif
                } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Copy \(title) link")
            }
        } label: { Text(title) }
    }

    private struct Release: Decodable {
        let tag_name: String
        let html_url: URL
        let draft: Bool

        var version: String { String(tag_name.drop(while: { $0 == "v" })) }
        var isValid: Bool {
            let parts = version.split(separator: ".", omittingEmptySubsequences: false)
            return !draft && parts.count == 3 && parts.allSatisfy { Int($0) != nil }
                && html_url.scheme == "https" && html_url.host == "github.com"
                && html_url.path.hasPrefix("/jpwatters/APRSERJi/releases/tag/")
        }
    }

    @MainActor
    private func checkForUpdates() async {
        let url = URL(string: "https://api.github.com/repos/jpwatters/APRSERJi/releases?per_page=20")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                status = "GitHub couldn’t check for updates. Open GitHub releases to check manually."
                return
            }
            let releases = try JSONDecoder().decode([Release].self, from: data)
            guard let latest = releases.filter(\.isValid).max(by: {
                $0.version.compare($1.version, options: .numeric) == .orderedAscending
            }) else {
                status = "GitHub has no published Apple builds."
                return
            }
            if latest.version.compare(AppInfo.version, options: .numeric) == .orderedDescending {
                status = "Version \(latest.version) is available."
                releaseURL = latest.html_url
            } else {
                status = "You’re running the latest published version."
            }
        } catch {
            guard !Task.isCancelled else { return }
            status = "Couldn’t check for updates. Open GitHub releases to check manually."
        }
    }
}
#endif
