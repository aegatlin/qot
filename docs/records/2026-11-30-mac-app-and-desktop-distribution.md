# The Mac app, how it ships, and other desktops

Status: decided
Date: 2026-11-30
Question: How is the Mac app built and distributed, and what does that mean
for the desktops that come after it (Linux, Windows, tablets)?

## Answer

1. **The Mac app is native SwiftUI, a target (`QotMac`) in
   `client_apple/Qot.xcodeproj`**, over QotKit, as
   `2026-11-04-repo-layout-for-clients.md` (rule 4) already said. It is its
   own target with its own folder (`Mac/`), not the iPhone target made
   multiplatform and not Mac Catalyst. What both apps use is in `Common/`.
2. **It has the iPhone app's bundle id, `llc.abstractsyntax.qot`**, so it is
   the macOS platform of the same App Store Connect app: one record, one
   App ID, the same App Group, and a universal purchase if anything is ever
   sold through Apple.
3. **It is sandboxed from the first build.** A sandboxed app can be signed
   for any channel later; an unsandboxed one can't go to the App Store.
4. **It ships through TestFlight, then the Mac App Store**, built by the
   Xcode Cloud workflow that ships the iPhone app (a second Archive action,
   for macOS). A notarized download and a `brew` cask come when someone
   wants them (#122).
5. **The Mac app and the `qot` CLI on the same Mac are two devices** that
   sync through the server; they don't share a store.
6. **Linux and Windows get the installed PWA now, and later a small Tauri
   shell around it** in `client_desktop/` (#123). The Mac stays native.

## Why

**A separate target.** Much of the iPhone app is iPhone-only: the Live
Activity and `AVAudioSession` of voice memos, `BGAppRefreshTask`, the Watch.
The Mac app has a different shape: it lives in the menu bar, its capture is a
floating panel behind a shortcut that works from any app, its list and editor
sit side by side. One target would be `#if os` throughout. What is the same
(the model over QotKit, the attachment views, the note row, sign-in helpers,
`AddNoteIntent`) is compiled into both from `Common/`, and the rules stay
where they were, in QotKit and `qot_core`.

**The same bundle id.** App Store Connect adds a platform to an existing app
only for a build with that app's bundle id, and the result is one listing.
The two targets build for different SDKs, so the shared id causes no clash
in the project.

**TestFlight first.** The goal is dogfooding. The pipeline exists (Xcode
Cloud builds every push to `main`), the friends using the iPhone app already
have TestFlight, and updates arrive on their own. The cask is attractive for
a tool whose first client is a CLI, but it is a second pipeline (a Developer
ID certificate, which only the Account Holder can make, notarization,
Sparkle for updates) to build and keep working for the same handful of
people. Xcode Cloud can also notarize a Developer ID archive, so the second
pipeline may turn out to be a second workflow rather than a GitHub Action.

**Two devices on one Mac.** The sandbox keeps the app out of the CLI's data
directory, and the CLI is not in the app's App Group. The two also lock
their stores differently (`flock` on `store.lock` and `sync.lock` in QotKit;
the CLI's own way). Sharing one store is possible (the CLI could use the
group container) but is its own design job, and sync already makes a note
typed in one appear in the other.

**The capture shortcut is a Carbon hot key** (`RegisterEventHotKey`). It is
the system's way to have a shortcut that works from any app: it works in the
sandbox and asks for no permission. An event tap would need Accessibility
access. No dependency is added for it.

**A universal build.** macOS 26, the deployment target, still runs on Intel
Macs, and Xcode archives a Mac app for both architectures by default, so a
release of the core is built for both (`scripts/build-apple-core --release`
joins them with `lipo`). Debug builds stay on the host's architecture.

**Other desktops.** The capture surfaces are native on every platform, and
they are the product; the shared logic is already in Rust. So each ecosystem
gets a thin native layer where it has surfaces worth it (Apple, later
Android), and everything else runs the PWA. Where a desktop needs more than
a browser gives (a tray icon, a shortcut that works from any app, starting
at login), a Tauri shell supplies those around the PWA's own UI: a small
Rust program, permissively licensed, which could link `qot_core` directly
instead of the wasm build. Building the Mac app that way instead would give
up QotKit, App Intents (Shortcuts, Spotlight, Siri), widgets and Sign in
with Apple's native sheet to save the thinnest part of the work.

## Options considered

Building it:

| Option | Verdict |
|---|---|
| **A native Mac target over QotKit** | Chosen |
| The iPhone target made multiplatform | Rejected: the two apps differ in shape and in most of their platform code |
| Mac Catalyst | Rejected: an iPad app in a window; no menu bar item, awkward panels and hot keys |
| Tauri or Electron around the PWA, on the Mac too | Rejected for the Mac (see above); the plan for Linux and Windows |
| A Rust UI toolkit (egui, iced, Slint, Dioxus) | Rejected: none looks or behaves native, and Slint's licence (GPL or its own) doesn't fit the dependency rule |

Shipping it:

| Option | Verdict |
|---|---|
| **TestFlight, then the Mac App Store** | Chosen: the existing pipeline |
| Developer ID, notarized download, `brew` cask | Deferred (#122) |
| Both | Where this likely ends up; the sandboxed target allows it |

## Not verified

- **A signed, sandboxed build has not run.** Checked on 2026-11-30 with an
  unsigned build only (this Mac wasn't registered with the developer
  account): the window, the editor, quick capture, the shortcut, Settings.
  Not yet seen working: the App Group container (an iOS-style `group.` id on
  macOS must be authorized by the provisioning profile, which
  `REGISTER_APP_GROUPS` asks automatic signing for), the Keychain, Sign in
  with Apple, and sign-in and sync inside the app. #73 stays open until
  they are.
- Apple's in-app purchase rules and a paid feature billed with Stripe: the
  iPhone app has the same question, and it belongs to #112.
- The Tauri claims (its plugins for tray, global shortcut, autostart and
  updates; WebKitGTK being its weak point on Linux) are from memory, not
  rechecked. Check before starting #123.

## Sources

- [Add platforms](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/) (Apple: a macOS version uses the iOS app's bundle id)
- [Simplify distribution in Xcode and Xcode Cloud](https://developer.apple.com/videos/play/wwdc2023/10224/) (Apple, WWDC23: a second Archive action for macOS; notarizing in Xcode Cloud)
- [App Groups: macOS vs iOS: Working Towards Harmony](https://developer.apple.com/forums/thread/721701) (Apple Developer Forums)
- [Accessing app group containers](https://developer.apple.com/documentation/xcode/accessing-app-group-containers) (Apple: a `group.` id needs the provisioning profile)
