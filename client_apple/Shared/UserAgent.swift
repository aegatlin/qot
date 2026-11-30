import Foundation
import QotKit

/// `qot-ios/<version> (iOS <version>; <model>)`, or on the Mac
/// `qot-mac/<version> (macOS <version>; <model>)`, sent with every request.
/// Shared by the apps and their extensions.
enum UserAgent {
    static let value: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let parts = [os.majorVersion, os.minorVersion] + (os.patchVersion > 0 ? [os.patchVersion] : [])
        let osVersion = parts.map(String.init).joined(separator: ".")
        #if os(macOS)
            return ServerAPI.userAgent(
                client: "mac", appVersion: version, osName: "macOS", osVersion: osVersion,
                model: sysctl("hw.model") ?? "Mac")
        #else
            return ServerAPI.userAgent(
                appVersion: version, osName: "iOS", osVersion: osVersion, model: modelIdentifier())
        #endif
    }()

    #if os(macOS)
        /// e.g. `Mac16,1` for `hw.model`.
        private static func sysctl(_ name: String) -> String? {
            var size = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
            var value = [CChar](repeating: 0, count: size)
            guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
            return String(decoding: value.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    #else
        /// e.g. `iPhone18,1`; in the simulator, the simulated model's.
        private static func modelIdentifier() -> String {
            if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
                return simulated
            }
            var info = utsname()
            uname(&info)
            return withUnsafeBytes(of: &info.machine) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
        }
    #endif
}
