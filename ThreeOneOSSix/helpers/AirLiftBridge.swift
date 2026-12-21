import Foundation

/// Thin availability bridge to AirliftRuntime.framework (the paired-device
/// engine 5013 embeds). Nothing is called through it yet: the framework is
/// only probed, so a build without it simply reports "not embedded" instead of
/// crashing.
///
/// When the framework is dropped into the target (Embed & Sign), the symbols
/// below become usable — they are the ones 5013's AirLiftService calls:
///   al_log_init, al_pairing_run_host, al_pairing_result_free,
///   al_set_target_host, al_set_target_hosts, al_clear_target_hosts,
///   al_find_app_container, al_exploit_run, al_exploit_write_dir,
///   al_exploit_inject_folder, al_zip_extract_all, al_device_respring,
///   al_string_free, afc_client_connect_rsd, afc_list_directory,
///   afc_file_open / afc_file_read / afc_file_write, afc_remove_path,
///   app_service_install / app_service_uninstall_app, tunnel_create_remotexpc
enum AirLiftBridge {
    private static let imageName = "AirliftRuntime"
    private static var handle: UnsafeMutableRawPointer? = load()

    private static func load() -> UnsafeMutableRawPointer? {
        if let fw = Bundle.main.privateFrameworksURL?
            .appendingPathComponent("\(imageName).framework") {
            let executable = fw.appendingPathComponent(imageName).path
            if FileManager.default.fileExists(atPath: executable),
               let h = dlopen(executable, RTLD_LAZY | RTLD_LOCAL) {
                return h
            }
        }
        // Developer build with the framework linked the classic way.
        return dlopen("@rpath/\(imageName).framework/\(imageName)", RTLD_LAZY | RTLD_LOCAL)
    }

    static var isAvailable: Bool { handle != nil }

    static var hasPairingAPI: Bool {
        symbol("al_pairing_run_host") != nil && symbol("al_set_target_host") != nil
    }

    static var hasAFC: Bool {
        symbol("afc_client_connect_rsd") != nil && symbol("afc_list_directory") != nil
    }

    static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        guard let handle else { return nil }
        return dlsym(handle, name)
    }

    static var statusText: String {
        guard isAvailable else { return "airlift: framework not embedded" }
        var parts: [String] = []
        if hasPairingAPI { parts.append("pairing") }
        if hasAFC { parts.append("afc") }
        if parts.isEmpty { return "airlift: framework loaded, symbols missing" }
        return "airlift: ready (\(parts.joined(separator: "+")))"
    }
}
