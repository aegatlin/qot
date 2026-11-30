import Foundation
import Testing

@testable import QotKit

/// Where the store goes: the App Group's container when the build may use
/// it, else the app's own directory. Never a second place for a build that
/// has the group, which would show an empty list beside the real notes.
struct AppGroupTests {
    let container = URL(fileURLWithPath: "/group")
    let support = URL(fileURLWithPath: "/support")

    @Test func aBuildWithTheGroupUsesItsContainer() {
        #expect(
            AppGroup.storeDirectory(container: container, entitled: true, applicationSupport: support)
                .path == "/group/qot")
    }

    @Test func withoutAContainerTheAppsOwnDirectoryIsUsed() {
        // iOS gives no container to a build without the group (a preview).
        #expect(
            AppGroup.storeDirectory(container: nil, entitled: true, applicationSupport: support)
                .path == "/support")
    }

    @Test func anUnsignedMacBuildKeepsToItsOwnNamedDirectory() {
        // macOS names the container for any app but lets only an entitled
        // one write there; outside the sandbox Application Support is the
        // person's, so the store gets a directory of its own in it.
        #expect(
            AppGroup.storeDirectory(container: container, entitled: false, applicationSupport: support)
                .path == "/support/llc.abstractsyntax.qot")
    }
}
