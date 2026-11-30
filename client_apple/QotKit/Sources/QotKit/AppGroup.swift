import Foundation
import Security

/// Where every Apple target (the iPhone app, its intents and widgets, the
/// Mac app) finds its note store and session. The iPhone and the Mac each
/// have their own: they are two devices that sync. The Watch doesn't: it
/// hands notes to the phone over WatchConnectivity.
public enum AppGroup {
    public static let id = "group.llc.abstractsyntax.qot"

    /// The note store in the App Group container. On the iPhone, notes from
    /// before the App Group (the app's own Application Support) are moved
    /// in; the Mac app never had such a store. A build that can't use the
    /// group (an unsigned one, a preview) keeps its notes in its own
    /// directory instead.
    public static func store() throws -> NoteStore {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
        let directory = storeDirectory(
            container: container, entitled: entitled, applicationSupport: support)
        let store = try NoteStore(directory: directory)
        #if os(iOS)
            if container != nil { try store.migrate(from: support) }
        #endif
        return store
    }

    /// Where the store is. iOS gives no container to a build without the
    /// group; macOS names one for any app but lets only an entitled build
    /// write there, so that is asked separately (`entitled`). Only a build
    /// without the group falls back: one that has it never gets a second,
    /// empty store because the first couldn't be read.
    static func storeDirectory(container: URL?, entitled: Bool, applicationSupport: URL) -> URL {
        guard let container else { return applicationSupport }
        guard entitled else {
            // Outside the sandbox this is the person's own Application
            // Support, so the store gets a directory named for the app.
            return applicationSupport.appendingPathComponent("llc.abstractsyntax.qot", isDirectory: true)
        }
        return container.appendingPathComponent("qot", isDirectory: true)
    }

    /// Whether this build is signed with the App Group.
    static var entitled: Bool {
        #if os(macOS)
            guard let task = SecTaskCreateFromSelf(nil),
                let groups = SecTaskCopyValueForEntitlement(
                    task, "com.apple.security.application-groups" as CFString, nil) as? [String]
            else { return false }
            return groups.contains(id)
        #else
            return true
        #endif
    }

    /// The session, in the Keychain. On the iPhone it is shared through the
    /// App Group, for the intents and widgets. On the Mac only the app
    /// reads it (its intents run in the app), so it stays in the app's own
    /// keychain group; sharing it there waits for a Mac widget.
    public static func credentials() -> KeychainCredentialStore {
        #if os(macOS)
            KeychainCredentialStore()
        #else
            KeychainCredentialStore(accessGroup: id)
        #endif
    }
}
