import Foundation
import LiftCore

/// DEBUG / pre-ASC source: Grok originals copied into Application Support.
/// The screenshot scripts (and a dev `-LiftPackRoot`) sideload the pack
/// folders; first-open prefetch does the same copy when a pack root is set.
/// Bytes are copied, never remuxed, so C2PA stays valid.
struct LocalPackClips: ClipSource {
    private static let lock = NSLock()
    private static var inFlight: Set<String> = []

    /// Where the app looks for already-delivered clips.
    static var installedRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ClipPacks", isDirectory: true)
    }

    /// Repo / sideload source: `LIFT_PACK_ROOT`, `-LiftPackRoot <path>`, or nil.
    static var sourceRoot: URL? {
        if let env = ProcessInfo.processInfo.environment["LIFT_PACK_ROOT"], !env.isEmpty {
            return URL(fileURLWithPath: env, isDirectory: true)
        }
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-LiftPackRoot"), i + 1 < args.count {
            return URL(fileURLWithPath: args[i + 1], isDirectory: true)
        }
        return nil
    }

    func state(forClip stem: String) async -> MediaStore.ClipState {
        let url = Self.installedRoot.appendingPathComponent(ClipPacks.relativePath(for: stem))
        if FileManager.default.fileExists(atPath: url.path) { return .ready(url) }
        let pack = ClipPacks.packID(for: stem)
        Self.lock.lock()
        let busy = pack.map { Self.inFlight.contains($0) } ?? false
        Self.lock.unlock()
        return busy ? .downloading : .unavailable
    }

    func prefetch(_ stems: [String]) async {
        let packs = Set(stems.compactMap(ClipPacks.packID(for:)))
        for pack in packs { await install(pack) }
    }

    private func install(_ pack: String) async {
        let dest = Self.installedRoot
        let fm = FileManager.default
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        // Already complete?
        let expected = pack == ClipPacks.coreID ? ClipPacks.core : ClipPacks.library
        if expected.contains(where: { fm.fileExists(atPath: dest.appendingPathComponent(ClipPacks.relativePath(for: $0)).path) }) {
            // If any file of the pack is here, treat the pack as present (sideload copies all).
            if expected.allSatisfy({ fm.fileExists(atPath: dest.appendingPathComponent(ClipPacks.relativePath(for: $0)).path) }) {
                return
            }
        }
        guard let source = Self.sourceRoot?.appendingPathComponent(pack, isDirectory: true),
              fm.fileExists(atPath: source.path) else { return }
        Self.lock.lock(); Self.inFlight.insert(pack); Self.lock.unlock()
        defer { Self.lock.lock(); Self.inFlight.remove(pack); Self.lock.unlock() }
        await Task.detached(priority: .utility) {
            for name in (try? fm.contentsOfDirectory(atPath: source.path)) ?? [] where name.hasSuffix(".mp4") {
                let from = source.appendingPathComponent(name)
                let to = dest.appendingPathComponent(name)
                if fm.fileExists(atPath: to.path) { continue }
                try? fm.copyItem(at: from, to: to)
            }
        }.value
    }
}
