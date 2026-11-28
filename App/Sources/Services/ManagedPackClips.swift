import Foundation
import LiftCore

#if canImport(BackgroundAssets)
import BackgroundAssets
import System
#endif

/// iOS 26+ Apple-hosted managed packs. Used only when
/// `MediaPolicy.appleHostedPacks` is on (off until App Store Connect hosting
/// is set up — see design/redesign-v2/apple-hosted-packs-setup.md).
///
/// File URLs come from `AssetPackManager.url(for:)` so the bytes stay the
/// originals (C2PA intact). Those URLs must not be persisted across launches.
@available(iOS 26, *)
struct ManagedPackClips: ClipSource {
    private static let lock = NSLock()
    private static var inFlight: Set<String> = []

    func state(forClip stem: String) async -> MediaStore.ClipState {
        #if canImport(BackgroundAssets)
        let path = ClipPacks.relativePath(for: stem)
        if let url = try? AssetPackManager.shared.url(for: FilePath(path)),
           FileManager.default.fileExists(atPath: url.path) {
            return .ready(url)
        }
        #endif
        let pack = ClipPacks.packID(for: stem)
        Self.lock.lock()
        let busy = pack.map { Self.inFlight.contains($0) } ?? false
        Self.lock.unlock()
        return busy ? .downloading : .unavailable
    }

    func prefetch(_ stems: [String]) async {
        #if canImport(BackgroundAssets)
        let packs = Set(stems.compactMap(ClipPacks.packID(for:)))
        for id in packs {
            Self.lock.lock(); Self.inFlight.insert(id); Self.lock.unlock()
            defer { Self.lock.lock(); Self.inFlight.remove(id); Self.lock.unlock() }
            // Bounded: no pack uploaded, offline, or a stalled transfer must never hold a caller
            // (the system keeps downloading in the background; the next open finds it ready).
            await Self.withTimeout(seconds: 90) {
                do {
                    let pack = try await AssetPackManager.shared.assetPack(withID: id)
                    try await AssetPackManager.shared.ensureLocalAvailability(of: pack)
                } catch {
                    // Leave the hero on its frame.
                }
            }
        }
        #endif
    }

    /// Runs `work`, giving up waiting after `seconds`.
    private static func withTimeout(seconds: Double, _ work: @escaping @Sendable () async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)) }
            _ = await group.next()
            group.cancelAll()
        }
    }
}
