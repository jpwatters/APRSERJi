import AprsCore
import Foundation

enum DeviceRegistryRefresh {
    static func run(in directory: URL) async {
        let registry = DeviceRegistry.shared
        let cache = directory.appendingPathComponent(registry.fileName)
        func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
        var next: Int64
        if let text = try? String(contentsOf: cache, encoding: .utf8),
           let saved = try? registry.installFile(text: text) {
            next = saved
        } else {
            let seed = registry.initialFile(now: now())
            try? seed.write(to: cache, atomically: true, encoding: .utf8)
            next = (try? registry.installFile(text: seed)) ?? now()
        }
        guard let url = URL(string: registry.sourceUrl) else { return }
        while !Task.isCancelled {
            let time = now()
            next = registry.validNextCheck(next: next, now: time)
            if next > time {
                do { try await Task.sleep(nanoseconds: UInt64(min(next - time, 3_600_000)) * 1_000_000) }
                catch { return }
                continue
            }
            do {
                let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 30))
                guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000,
                      let json = String(data: data, encoding: .utf8) else { throw URLError(.badServerResponse) }
                let text = try registry.updatedFile(json: json, now: now())
                try text.write(to: cache, atomically: true, encoding: .utf8)
                next = try registry.installFile(text: text)
            } catch {
                next = now() + registry.retryMillis
            }
        }
    }
}
