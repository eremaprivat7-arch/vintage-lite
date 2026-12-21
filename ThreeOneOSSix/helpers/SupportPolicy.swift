import Foundation

/// Route table mirrored from 5013 3.2.22 (see docs/5013_PARITY_RU.md).
///
/// 5013 ships four sandbox backends on top of the kernel chain:
///   kexploit_opa334 + sandbox_escape → iOS 17.0–17.7.x / 18.0–18.7.1
///   bad_query                        → iOS 26.0–26.6.1
///   worse_query                      → iOS 26.7–26.7.2 / 27.0–27.3 beta 1
///   hotd0g                           → second, independent route inside the
///                                      worse_query tier (VoiceShortcuts XPC +
///                                      FileProvider carrier)
///   AirLift                          → 18.7.2–18.7.10 / 26.7.3+ / 27.3 beta 2+
///                                      (paired-device tunnel, needs a pairing
///                                      record and LocalDevVPN)
enum ExploitSupportPolicy {
    static let verifiedIOS15Range = "15.7.x (MHA)"
    static let verifiedIOS16Range = "16.7.x (MHA / TrollStore)"
    static let verifiedIOS17Range = "17.0–17.7.x"
    static let verifiedIOS18Range = "18.0–18.7.1"
    static let verifiedIOS18AirLiftRange = "18.7.2–18.7.10"
    static let verifiedIOS26BadQueryRange = "26.0–26.6.1"
    static let verifiedIOS26WorseQueryRange = "26.7–26.7.2"
    static let verifiedIOS26AirLiftRange = "26.7.3+"
    static let verifiedIOS27Range = "27.0–27.3 beta 1"
    static let verifiedIOS27AirLiftRange = "27.3 beta 2+ / RC"

    static func supportsKernelExploit(major: Int, minor: Int, patch: Int) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }

        if major == 17 {
            return minor <= 7
        }

        if major == 18 {
            return minor < 7 || (minor == 7 && patch <= 1)
        }

        return false
    }

    /// bad_query still works on the builds it was verified for; it is kept as
    /// the primary backend there because it also reaches System Data.
    static func supportsBadQuery(major: Int, minor: Int, patch: Int) -> Bool {
        guard major == 26, minor >= 0, patch >= 0 else { return false }
        return minor < 6 || (minor == 6 && patch <= 1)
    }

    /// worse_query covers 26.7–26.7.2 and 27.0–27.3 beta 1.
    /// From 27.3 beta 2 the build string ends in `b2`/`RC` and 5013 switches
    /// to AirLift; pass the build string so the split can be made when the
    /// runtime reports it.
    static func supportsWorseQuery(major: Int, minor: Int, patch: Int,
                                   build: String = "") -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if major == 26 {
            return minor == 7 && patch <= 2
        }
        if major == 27 {
            guard minor <= 3 else { return false }
            if minor == 3 && isPostBeta1(build) { return false }
            return true
        }
        return false
    }

    /// hotd0g is a second route that lives beside worse_query: on 26.7+ and
    /// 27.x it can grant paths worse_query refuses, and it survives the
    /// App-Group entitlement being absent.
    static func supportsHotD0G(major: Int, minor: Int, patch: Int) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if major == 26 { return minor >= 7 }
        if major == 27 { return true }
        return false
    }

    /// AirLift is not a sandbox token at all: it pairs with the device (or
    /// talks to a paired one over LocalDevVPN) and moves files through the
    /// AFC service, so it covers the versions where both token backends died.
    static func supportsAirLift(major: Int, minor: Int, patch: Int,
                                build: String = "") -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if major == 18 {
            return minor == 7 && patch >= 2
        }
        if major == 26 {
            return minor > 7 || (minor == 7 && patch >= 3)
        }
        if major == 27 {
            if minor > 3 { return true }
            if minor == 3 && isPostBeta1(build) { return true }
        }
        return false
    }

    /// 27.3 beta 2 / RC / release builds mark themselves in the build string
    /// (`24Cxxxxx` + suffix). beta 1 is the last worse_query build.
    private static func isPostBeta1(_ build: String) -> Bool {
        guard !build.isEmpty else { return false }
        let lower = build.lowercased()
        if lower.contains("rc") || lower.contains("release") { return true }
        guard let range = lower.range(of: "b") else { return false }
        let tail = lower[range.upperBound...]
        guard let digit = tail.first, let n = Int(String(digit)) else { return false }
        return n >= 2
    }

    static func isSupported(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        if supportsKernelExploit(major: major, minor: minor, patch: patch) { return true }
        if supportsBadQuery(major: major, minor: minor, patch: patch) { return true }
        if supportsWorseQuery(major: major, minor: minor, patch: patch, build: build) { return true }
        if supportsHotD0G(major: major, minor: minor, patch: patch) { return true }
        if supportsAirLift(major: major, minor: minor, patch: patch, build: build) { return true }
        return false
    }

    /// Kept for call sites that only have major/minor.
    static func isExperimental(major: Int, minor: Int) -> Bool {
        false
    }
}
