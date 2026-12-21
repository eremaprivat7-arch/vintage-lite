import Foundation

/// The container-access backend selected for the running OS.
///
/// - `kernel`: iOS 17/18 kernel exploit chain (unchanged from 3105).
/// - `badQuery`: the original bad_query grant for iOS 26.0–26.6.1.
/// - `worseQuery`: worse_query sandbox escape for iOS 26.7+ and 27.x.
/// - `hotD0G`: second, independent route inside the worse_query tier —
///   VoiceShortcuts XPC returns a FileProvider URL wrapper, the sandbox
///   extension it carries is consumed and kept in a small ring.
/// - `airLift`: paired-device tunnel. No sandbox token is involved; files move
///   through AFC, so token-based grant() cannot serve it.
enum SandboxBackend: String {
    case kernel
    case badQuery
    case worseQuery
    case hotD0G
    case airLift
    case unsupported

    var displayName: String {
        switch self {
        case .kernel: return "kernel"
        case .badQuery: return "bad_query"
        case .worseQuery: return "worse_query"
        case .hotD0G: return "hotd0g"
        case .airLift: return "airlift (pairing required)"
        case .unsupported: return "unsupported"
        }
    }

    /// Both token backends of the 26.7+/27 tier — they share the same
    /// reach rules in the app.
    var isWorseQueryTier: Bool { self == .worseQuery || self == .hotD0G }
}

/// How hotd0g is allowed to take part in the worse_query tier. Mirrors the
/// 5013 route setting: auto (worse_query first, hotd0g on failure), prefer
/// (hotd0g first) and worseOnly (hotd0g never used).
enum HotD0GRoute: String {
    case auto
    case prefer
    case worseOnly

    static var current: HotD0GRoute {
        let raw = UserDefaults.standard.string(forKey: "sandbox.hotd0g.route") ?? "auto"
        return HotD0GRoute(rawValue: raw) ?? .auto
    }
}

/// One place for every sandbox grant. Callers keep treating the return value as
/// an opaque `Int64` handle, so the rest of the app did not need to change.
enum SandboxAccess {
    static var backend: SandboxBackend {
        let v = AppInfo.versionTuple
        if ExploitSupportPolicy.supportsKernelExploit(major: v.major, minor: v.minor, patch: v.patch) {
            return .kernel
        }
        if ExploitSupportPolicy.supportsBadQuery(major: v.major, minor: v.minor, patch: v.patch) {
            return .badQuery
        }
        if ExploitSupportPolicy.supportsWorseQuery(major: v.major, minor: v.minor, patch: v.patch) {
            if HotD0GRoute.current == .prefer, hotD0GAvailable {
                return .hotD0G
            }
            return .worseQuery
        }
        if ExploitSupportPolicy.supportsHotD0G(major: v.major, minor: v.minor, patch: v.patch),
           HotD0GRoute.current != .worseOnly,
           hotD0GAvailable {
            return .hotD0G
        }
        if ExploitSupportPolicy.supportsAirLift(major: v.major, minor: v.minor, patch: v.patch) {
            return AirLiftBridge.isAvailable ? .airLift : .unsupported
        }
        return .unsupported
    }

    // MARK: - hotd0g

    /// True only when the VoiceShortcuts service actually answered. The probe
    /// is cached: it costs an XPC round trip.
    static var hotD0GAvailable: Bool {
        if let cached = hotD0GAvailabilityCache { return cached }
        let ok = hotd0g_available() == 1
        hotD0GAvailabilityCache = ok
        return ok
    }

    private static var hotD0GAvailabilityCache: Bool?

    /// Resets the cached probe so the next call re-connects (used by Settings →
    /// "test service").
    static func resetHotD0GProbe() {
        hotD0GAvailabilityCache = nil
        hotd0g_reset()
    }

    /// The FileProvider folder hotd0g uses as a carrier. Optional: without it
    /// the module falls back to the app's own Documents folder.
    static func setHotD0GCarrier(_ url: URL?) {
        hotd0g_set_carrier_url(url?.path)
    }

    static var hotD0GCarrierPath: String? {
        guard let c = hotd0g_carrier_path() else { return nil }
        return String(cString: c)
    }

    static var hotD0GStatus: String {
        guard let c = hotd0g_status() else { return "unavailable" }
        return String(cString: c)
    }

    // MARK: - App Group

    static var appGroup: String? {
        worse_query_app_group()
    }

    static var hasAppGroup: Bool { appGroup != nil }

    static var needsWorseQuery: Bool { backend.isWorseQueryTier }

    /// System Data and System Groups are only reachable through worse_query on
    /// iOS 27; iOS 26 (either backend) and the kernel path keep their old
    /// visibility rules.
    static var systemAreasReachable: Bool {
        switch backend {
        case .kernel, .badQuery:
            return true
        case .worseQuery, .hotD0G:
            return AppInfo.versionTuple.major >= 27
        case .airLift:
            return true
        case .unsupported:
            return false
        }
    }

    /// True when the current backend can reach Shared/SystemGroup containers
    /// (MobileGestalt cache, ConfigurationProfiles → Supervised Mode, …).
    static var systemGroupWritable: Bool {
        switch backend {
        case .worseQuery, .hotD0G, .kernel, .airLift:
            return true
        case .badQuery, .unsupported:
            return false
        }
    }

    /// True when worse_query's App-Group technique is REQUIRED but the device
    /// cannot run it (missing App Group entitlement, or a backend without
    /// SystemGroup reach).
    static var systemGroupFeaturesUnavailable: Bool {
        !systemGroupWritable
    }

    /// System Groups' parent cannot be listed on 27.0.1; callers fall back to
    /// probing known container names.
    static var systemGroupParentListable: Bool {
        let v = AppInfo.versionTuple
        return !(v.major == 27 && v.minor == 0 && v.patch == 1)
    }

    /// Heals an interrupted Caches swap. Called once at launch.
    static func prepare() {
        switch backend {
        case .worseQuery:
            if !worse_query_recover() {
                log("sandbox: worse_query recovery skipped or needs attention")
            }
        case .hotD0G:
            log("sandbox: hotd0g route, carrier=\(hotD0GCarrierPath ?? "app Documents")")
        default:
            break
        }
    }

    /// A lightweight activation probe used by the UI.
    static func probe() -> Bool {
        switch backend {
        case .kernel:
            return KernelExploit.hasKernelSandboxAccess()
        case .badQuery:
            let handle = grant(path: ContainerStore.appDataRoot)
            if handle >= 0 {
                release(handle)
                return true
            }
            return false
        case .worseQuery:
            guard let group = appGroup,
                  let groupURL = FileManager.default.containerURL(
                    forSecurityApplicationGroupIdentifier: group
                  ) else {
                log("sandbox: no App Group entitlement — worse_query cannot run")
                return false
            }
            // Exercise the real query path on our own group container first;
            // the parent container root is not grantable on every iOS 26 build.
            if grant(path: groupURL.path) >= 0 {
                return true
            }
            let handle = grant(path: ContainerStore.appDataRoot)
            if handle >= 0 {
                return true
            }
            // Same fallback 5013 performs: only when worse_query fails.
            if HotD0GRoute.current != .worseOnly, hotD0GAvailable, hotd0g_probe_service() == 1 {
                log("sandbox: worse_query probe failed — hotd0g probe active")
                return true
            }
            log("sandbox: worse_query probe failed on the App Group and app-data root")
            return false
        case .hotD0G:
            return hotd0g_probe_service() == 1 && grant(path: ContainerStore.appDataRoot) >= 0
        case .airLift:
            log("sandbox: airlift route — pairing file required, token grants unavailable")
            return AirLiftBridge.isAvailable
        case .unsupported:
            return false
        }
    }

    static func grant(path: String) -> Int64 {
        let clean = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        switch backend {
        case .kernel, .airLift:
            return -1
        case .badQuery:
            var pathC = clean.utf8CString.map { Int8($0) }
            return bad_query(&pathC, true, nil, false)
        case .worseQuery:
            var pathC = clean.utf8CString.map { Int8($0) }
            let handle = worse_query_grant(&pathC)
            guard handle < 0, HotD0GRoute.current == .auto, hotD0GAvailable else {
                return handle
            }
            return hotd0g_grant(&pathC)
        case .hotD0G:
            var pathC = clean.utf8CString.map { Int8($0) }
            return hotd0g_grant(&pathC)
        case .unsupported:
            return -1
        }
    }

    static func release(_ handle: Int64) {
        guard handle >= 0 else { return }
        switch backend {
        case .kernel, .airLift:
            break
        case .badQuery:
            bad_query_release(handle)
        case .worseQuery, .hotD0G:
            // Handles are not interchangeable between the two token stacks, so
            // ask both: each rejects handles it did not hand out.
            worse_query_release(handle)
            hotd0g_release(handle)
        case .unsupported:
            break
        }
    }
}
