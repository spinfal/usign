# Installed Apps Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an opt-in Installed segment to the Library that lists the apps on the device and lets the user size, browse, clear, back up and restore their data, using whichever file-access method the device supports (pasted blobswap tokens, hotd0g, worse_query).

**Architecture:** Logic that runs anywhere (token parsing, method ordering, container metadata, sizing, backup and restore, version gates) lives in a new local Swift package, `InstalledAppsCore`, with unit tests that CI runs on every build. Code that only works on a device (sandbox extension calls, the vendored hotd0g, LaunchServices and worse_query Objective-C, private icon APIs, SwiftUI screens) lives in the Vallum target and is checked on the owner's phone at the end of its task. A `FileAccessCoordinator` hides which method is active from the rest of the app.

**Tech Stack:** Swift 5 mode, SwiftUI with UIKit, Objective-C through the existing bridging header, ZIPFoundation 0.9.19, XCTest through `swift test`, GitHub Actions on the `xcode-27` runner.

**Spec:** `docs/design/2026-12-20-installed-apps.md`

**Scope:** This plan covers phases 1 to 4 of the spec (file access, the app list without pairing, data actions, worse_query). Phase 5 (pairing: uninstall, icons, versions, the authoritative list) gets its own plan once Task 5's device gate has run, because its result can change the order of work.

## Global Constraints

- iOS 16 deployment target, Swift 5 language mode, Xcode 27.2 in CI. Nothing can be built locally.
- The tab is opt-in. No access method runs until the user turns it on in Settings > Installed Apps.
- Vallum keeps the bundle ID `rip.spin.vallum`. No data migration.
- No submodule forks or local patches to Zsign or IDeviceKit.
- Vendored code (WQFiles, hotd0g, worse_query) is GPL-3.0-or-later: keep each file's license header, add a header line with the upstream repo and the pinned commit, and credit the author in the README Credits section and in `license_plist.yml`.
- Never send bundle IDs off the device unless the App Store icon lookup setting (off by default) is on.
- Grants and token consumption happen once per launch and are reused, never inside a view body or refresh loop.
- Every destructive action confirms first, names the app, and lists the folders it covers. Restore saves a safety backup of the current data before it changes anything.
- Settings keys use the prefix `Vallum.installedApps.`.
- Comments, markdown and user-facing strings use plain English with no em dashes and no semicolons (a hook rejects them). New user-facing strings go through `.localized(...)`.
- Commit messages are 3 to 6 words with no description, no prefix and no co-author line.
- Work happens on a branch named `installed-apps`, created from `vallum`.

## Review Focus

1. A pasted token that iOS no longer honours (after a reboot or a re-sign) must show as not working on the setup page and must not crash or hang the list. Pinned by `test_statusAfterFailedConsume` in Task 1.
2. An app's data folder that contains a symlink pointing outside it must never be followed by sizing, clearing or backup. Pinned by `test_sizerDoesNotFollowSymlinks` in Task 6 and `test_clearAllDataLeavesSymlinkTargetsAlone` in Task 8.
3. A file that disappears or cannot be read while a size or backup runs (the app is still running) must be skipped, not fail the whole action. Pinned by `test_sizerSkipsUnreadableEntries` in Task 6 and `test_backupSkipsVanishedFiles` in Task 8.
4. A restore that fails partway must leave the data folder as it was before the restore. Pinned by `test_restoreRollsBackOnFailure` in Task 8.
5. A huge data folder must not block the UI, and leaving the screen must stop the walk. Pinned by `test_sizerStopsWhenCancelled` in Task 6.

---

### Task 1: Core package, CI step and sandbox tokens

**Files:**
- Create: `InstalledAppsCore/Package.swift`
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/SandboxToken.swift`
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/TokenStore.swift`
- Create: `InstalledAppsCore/Tests/InstalledAppsCoreTests/TokenTests.swift`
- Modify: `.github/workflows/beta.yml` (new step after "Mach-O patch tests")
- Modify: `Vallum.xcodeproj/project.pbxproj` (link the package to the Vallum target)

**Interfaces:**
- Produces:
  - `public struct SandboxToken: Codable, Hashable { public let raw: String; public init?(raw: String); public var path: String; public func covers(_ path: String) -> Bool }`
  - `public enum TokenStatus: Equatable { case untested, working, failed(code: Int64) }`
  - `public final class TokenStore { public init(defaults: UserDefaults, key: String = "Vallum.installedApps.tokens"); public private(set) var tokens: [SandboxToken]; @discardableResult public func add(pasted text: String) -> [SandboxToken]; public func remove(_ token: SandboxToken); public func token(covering path: String) -> SandboxToken?; public func status(for token: SandboxToken) -> TokenStatus; public func record(consumeResult: Int64, for token: SandboxToken) }`

- [ ] **Step 1: Create the package and CI step.** `Package.swift` declares `platforms: [.iOS(.v16), .macOS(.v13)]`, one library product `InstalledAppsCore`, a dependency on ZIPFoundation `.upToNextMinor(from: "0.9.19")`, and a test target. In `beta.yml` add a step named `Core tests` that runs `swift test --package-path InstalledAppsCore`. Link the package to the Vallum target in the pbxproj the same way `XCLocalSwiftPackageReference "Zsign"` and its product dependency are wired (a local package reference, a product dependency, a build file in the Frameworks phase, and an entry in `packageReferences`).

- [ ] **Step 2: Write the failing tests** in `TokenTests.swift`:

```swift
func test_tokenPathIsLastField() {
	let token = SandboxToken(raw: "abc;00;0000000000000002;com.apple.app-sandbox.read-write;01;01000011;0000000000000001;/var/mobile/Containers/Data/Application")
	XCTAssertEqual(token?.path, "/private/var/mobile/Containers/Data/Application")
}
func test_tokenWithoutSemicolonIsRejected() { XCTAssertNil(SandboxToken(raw: "not a token")) }
func test_coversChildPathsOnly() {
	let token = SandboxToken(raw: "a;b;/private/var/mobile/Containers")!
	XCTAssertTrue(token.covers("/private/var/mobile/Containers/Data/Application/X"))
	XCTAssertTrue(token.covers("/var/mobile/Containers"))
	XCTAssertFalse(token.covers("/private/var/mobile/ContainersOther"))
	XCTAssertFalse(token.covers("/private/var/mobile"))
}
func test_addSplitsLinesAndSkipsDuplicatesAndJunk() {
	let store = TokenStore(defaults: UserDefaults(suiteName: #function)!)
	let added = store.add(pasted: "a;b;/private/var/mobile/Containers\n\njunk\na;b;/private/var/mobile/Containers\n")
	XCTAssertEqual(added.count, 1)
	XCTAssertEqual(store.tokens.count, 1)
}
func test_tokensPersist() {
	let defaults = UserDefaults(suiteName: #function)!
	TokenStore(defaults: defaults).add(pasted: "a;b;/private/var/mobile/Media")
	XCTAssertEqual(TokenStore(defaults: defaults).tokens.map(\.path), ["/private/var/mobile/Media"])
}
func test_statusAfterFailedConsume() {
	let store = TokenStore(defaults: UserDefaults(suiteName: #function)!)
	let token = store.add(pasted: "a;b;/private/var/mobile/Media")[0]
	XCTAssertEqual(store.status(for: token), .untested)
	store.record(consumeResult: -1, for: token)
	XCTAssertEqual(store.status(for: token), .failed(code: -1))
	store.record(consumeResult: 7, for: token)
	XCTAssertEqual(store.status(for: token), .working)
}
```

Each test clears its suite first with `UserDefaults().removePersistentDomain(forName: #function)`.

- [ ] **Step 3: Run the tests and see them fail.** Run: `gh workflow run "Beta Build" --repo spinfal/vallum --ref installed-apps -f screenshots=false`, then read the `Core tests` step log. Expected: compile failures for the missing types.

- [ ] **Step 4: Implement** `SandboxToken` and `TokenStore`. `path` is the text after the last `;`, with a leading `/var/` rewritten to `/private/var/`. `covers` compares normalized paths on whole path components. Status is kept in memory only (statuses are per launch).

- [ ] **Step 5: Run again.** Expected: `Core tests` passes and the app build succeeds with the package linked.

- [ ] **Step 6: Commit** `Add core package and tokens`.

### Task 2: Consuming tokens in the app

**Files:**
- Create: `Vallum/Utilities/Access/SandboxExtension.swift`
- Create: `Vallum/Utilities/Access/FileAccessProvider.swift`
- Create: `Vallum/Utilities/Access/TokenAccessProvider.swift`

**Interfaces:**
- Consumes: `TokenStore`, `SandboxToken`, `TokenStatus` (Task 1).
- Produces:
  - `enum SandboxExtension { static func consume(_ token: String) -> Int64; static func release(_ handle: Int64) }`
  - `protocol FileAccessProvider: AnyObject { var method: AccessMethod { get }; func prepare() async -> AccessState; func ensureAccess(to path: String) async -> Bool; func shutDown() }`
  - `final class TokenAccessProvider: FileAccessProvider { init(store: TokenStore) }`

- [ ] **Step 1: Implement `SandboxExtension`.** Look up `sandbox_extension_consume` and `sandbox_extension_release` with `dlsym(UnsafeMutableRawPointer(bitPattern: -2), ...)` (RTLD_DEFAULT) and call them through `@convention(c)` function types. A missing symbol returns -1 from `consume`.
- [ ] **Step 2: Implement `TokenAccessProvider`.** `prepare()` consumes every stored token once per launch, records each result with `record(consumeResult:for:)`, and returns `.working` if any token works, `.failed(reason:)` if all fail, `.unavailable(reason: "No tokens pasted")` if there are none. `ensureAccess(to:)` returns true when a working token covers the path. `shutDown()` releases the handles. (`AccessMethod` and `AccessState` come from Task 4. Until then define them in this file, and move them in Task 4.)
- [ ] **Step 3: Verify on the phone.** Build in CI, install with Vallum closed first, and temporarily call `prepare()` from a debug button in the setup screen stub. Paste a token made by blobswap, which is installed under the profile's App ID `app.kangaroo9759.sapphire5599`. Expected: the token reports `working`, and `FileManager.contentsOfDirectory(atPath: "/private/var/mobile/Containers/Data/Application")` returns folder names. Record the result in the task notes.
- [ ] **Step 4: Commit** `Consume pasted sandbox tokens`.

### Task 3: hotd0g in Vallum

**Files:**
- Create: `Vallum/Utilities/Access/Hotd0g/` with the vendored `WQHotdog.h` and `WQHotdog.m` from kolbicz/WQFiles, and the parts of `WQAccess.h/.m` they need
- Create: `Vallum/Utilities/Access/Hotd0gAccessProvider.swift`
- Create: `Vallum/Views/InstalledApps/CarrierFolderPicker.swift`
- Modify: `Vallum/Supporting Files/Feather-Bridging-Header.h`
- Modify: `README.md` (Credits), `license_plist.yml`

**Interfaces:**
- Consumes: `FileAccessProvider`, `SandboxExtension` (Task 2).
- Produces:
  - `final class Hotd0gAccessProvider: FileAccessProvider { init(carrierBookmarkKey: String = "Vallum.installedApps.carrierBookmark") }`
  - `struct CarrierFolderPicker: UIViewControllerRepresentable { let onPick: (URL) -> Void }`, which opens `UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)`
  - `Hotd0gAccessProvider.needsCarrierFolder: Bool` and `func setCarrierFolder(_ url: URL) throws`

- [ ] **Step 1: Vendor the code.** Copy the files at the newest WQFiles commit and record that commit in each file's header. Do not vendor the original proof of concept's connect call (`getVoiceShortcutsWithCompletion:`): it is refused for sideloaded apps and kills the connection. Keep WQFiles' handling for extra extensions in replies (cap of 32), the bound on held grants (192, oldest released first), and the bookmark key stripping that avoids the Siri service leak.
- [ ] **Step 2: Implement `Hotd0gAccessProvider`.** `prepare()` connects and grants `/private/var/mobile/Containers/Data/Application`. On iOS 18 and later it needs a carrier: try Vallum's own Documents bookmark first, then a stored folder bookmark. If neither works, set `needsCarrierFolder` and return `.unavailable(reason:)`. Map the XPC error 4097 and EPERM to `.failed(reason: "The Siri service did not answer. Restart your device and try again.")`.
- [ ] **Step 3: Verify on the phone.** With Vallum installed as `rip.spin.vallum`, run `prepare()` from the debug button. Expected: one of three results, recorded in the task notes: `working` with the Data/Application folders listed, `unavailable` asking for a carrier folder (then pick one with `CarrierFolderPicker` and retry), or `failed` with the error code. A failure here is an accepted result: the spec routes the owner through pasted tokens.
- [ ] **Step 4: Add credits** for lost/lostfnm and kolbicz to the README Credits section and `license_plist.yml`.
- [ ] **Step 5: Commit** `Add hotd0g file access`.

### Task 4: Access coordinator and setup page

**Files:**
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/AccessModel.swift`
- Create: `InstalledAppsCore/Tests/InstalledAppsCoreTests/AccessModelTests.swift`
- Create: `Vallum/Utilities/Access/FileAccessCoordinator.swift`
- Create: `Vallum/Views/Settings/Installed Apps/InstalledAppsSetupView.swift`
- Modify: `Vallum/Views/Settings/SettingsView.swift` (new `SettingsPage.installedApps` case, link and destination)

**Interfaces:**
- Consumes: the providers from Tasks 2 and 3.
- Produces:
  - `public enum AccessMethod: String, Codable, CaseIterable { case tokens, hotd0g, worseQuery }`
  - `public enum AccessState: Equatable { case off, untested, working, unavailable(reason: String), failed(reason: String) }`
  - `public struct AccessPreferences { public init(defaults: UserDefaults); public func isEnabled(_ method: AccessMethod) -> Bool; public func setEnabled(_ enabled: Bool, for method: AccessMethod) }`, stored under `Vallum.installedApps.enabled.<rawValue>`, all off by default
  - `public struct AccessChoiceCache { public init(defaults: UserDefaults); public func remembered(build: String, signature: String) -> AccessMethod?; public func remember(_ method: AccessMethod, build: String, signature: String) }`
  - `public func orderedMethods(enabled: Set<AccessMethod>, remembered: AccessMethod?) -> [AccessMethod]`
  - `@MainActor final class FileAccessCoordinator: ObservableObject { static let shared; @Published private(set) var states: [AccessMethod: AccessState]; @Published private(set) var activeMethod: AccessMethod?; func start() async; func ensureAccess(to path: String) async -> Bool; func setEnabled(_ enabled: Bool, for method: AccessMethod) async }`

- [ ] **Step 1: Write the failing tests:**

```swift
func test_everythingIsOffByDefault() {
	let prefs = AccessPreferences(defaults: UserDefaults(suiteName: #function)!)
	XCTAssertTrue(AccessMethod.allCases.allSatisfy { !prefs.isEnabled($0) })
}
func test_orderIsTokensThenHotd0gThenWorseQuery() {
	XCTAssertEqual(orderedMethods(enabled: [.worseQuery, .hotd0g, .tokens], remembered: nil), [.tokens, .hotd0g, .worseQuery])
}
func test_rememberedMethodGoesFirst() {
	XCTAssertEqual(orderedMethods(enabled: [.tokens, .hotd0g], remembered: .hotd0g), [.hotd0g, .tokens])
}
func test_disabledMethodsAreSkippedEvenIfRemembered() {
	XCTAssertEqual(orderedMethods(enabled: [.tokens], remembered: .hotd0g), [.tokens])
}
func test_cacheIsKeyedByBuildAndSignature() {
	let cache = AccessChoiceCache(defaults: UserDefaults(suiteName: #function)!)
	cache.remember(.hotd0g, build: "24C65", signature: "A")
	XCTAssertEqual(cache.remembered(build: "24C65", signature: "A"), .hotd0g)
	XCTAssertNil(cache.remembered(build: "24C69", signature: "A"))
	XCTAssertNil(cache.remembered(build: "24C65", signature: "B"))
}
```

- [ ] **Step 2: Run them and see them fail** (same CI command as Task 1). Expected: missing symbols.
- [ ] **Step 3: Implement** `AccessModel.swift`, moving `AccessMethod` and `AccessState` out of Task 2's file. In the coordinator, `start()` does nothing unless at least one method is enabled. It prepares the enabled providers in `orderedMethods` order, sets `activeMethod` to the first that is `.working`, and remembers it. The build comes from `sysctlbyname("kern.osversion")`. The signature is the SHA-256 of Vallum's main executable's code directory, or of the executable file if that is simpler. `start()` runs once per launch, from the setup page or the Installed segment, never at app launch. `setEnabled(false, for:)` calls that provider's `shutDown()`, which releases its grants, and clears `activeMethod` if it was that method.
- [ ] **Step 4: Run the tests.** Expected: pass.
- [ ] **Step 5: Build the setup page.** One section per method with a switch, its state text, and its explanation. The tokens section has a paste field and a list of tokens with their folder and status, with swipe to delete. The hotd0g section has "Choose carrier folder" when `needsCarrierFolder` is set, and the restart hint after a Siri failure. The App Store icon lookup switch (`Vallum.installedApps.appStoreIcons`, off) appears from Task 6. The intro text says what these methods are, that they use iOS bugs, that access stays on this device, and that hotd0g can require a restart. Remove the Task 2 and Task 3 debug buttons.
- [ ] **Step 6: Verify on the phone.** Expected: with all switches off, nothing is probed (no Siri connection in the Logs page). Turning on Tokens with a pasted blobswap token shows "Working". The states survive leaving and reopening the page.
- [ ] **Step 7: Commit** `Add access setup page`.

### Task 5: Device gate

**Files:**
- Modify: `docs/design/2026-12-20-installed-apps.md` (add a "Phase 1 result" section)

- [ ] **Step 1:** On the owner's phone, with the Task 4 build, record which routes reach `/private/var/mobile/Containers/Data/Application`: pasted blobswap tokens, and hotd0g in Vallum. Also record which other roots the tokens cover (Containers, Library, Media).
- [ ] **Step 2:** If at least one route works, continue with Task 6. If none works, stop and tell the owner. Per the spec, pairing then moves to the front and its own plan comes before Tasks 6 to 9.
- [ ] **Step 3: Commit** `Record installed apps device gate`.

### Task 6: App list, names, icons and sizes

**Files:**
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/ContainerMetadata.swift`
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/InstalledApp.swift`
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/DirectorySizer.swift`
- Create: `InstalledAppsCore/Tests/InstalledAppsCoreTests/ListTests.swift`
- Create: `Vallum/Utilities/Access/LaunchServices/` with the vendored `WQLaunchServices.h/.m` from WQFiles at the same commit as Task 3, including its built-in name table for Apple apps
- Create: `Vallum/Utilities/Access/AppNameDatabase.swift`
- Create: `Vallum/Utilities/Access/AppIconProvider.swift` and `Vallum/Utilities/Access/VLAppIcon.h/.m`
- Create: `Vallum/Views/InstalledApps/InstalledAppsViewModel.swift`

**Interfaces:**
- Consumes: `FileAccessCoordinator.ensureAccess(to:)` (Task 4).
- Produces:
  - `public struct ContainerMetadata: Equatable { public let identifier: String; public let containerURL: URL; public init?(containerURL: URL) }`, reading `MCMMetadataIdentifier` from `.com.apple.mobile_container_manager.metadata.plist`
  - `public struct InstalledApp: Identifiable, Hashable { public var id: String { bundleID }; public let bundleID: String; public var name: String?; public var version: String?; public var isSystem: Bool; public var dataContainer: URL?; public var relatedGroups: [URL] }`
  - `public func buildInstalledApps(dataContainers: [ContainerMetadata], groupContainers: [ContainerMetadata], names: [String: String]) -> [InstalledApp]`, sorted by display name then bundle ID, `isSystem` when the bundle ID starts with `com.apple.`
  - `public func relatedGroupIdentifiers(for bundleID: String, in groupIDs: [String]) -> [String]`. A group matches when, after removing a leading `group.`, it equals the bundle ID, starts with the bundle ID plus `.`, or the bundle ID starts with it plus `.`
  - `public enum DirectorySizer { public static func allocatedSize(of url: URL, isCancelled: () -> Bool) throws -> Int64 }`, which throws `CancellationError` when cancelled
  - `enum AppNameDatabase { static func names() -> [String: String] }` (bundle ID to name)
  - `enum AppIconProvider { static func icon(for bundleID: String) async -> UIImage? }`
  - `@MainActor final class InstalledAppsViewModel: ObservableObject { @Published private(set) var apps: [InstalledApp]; @Published private(set) var sizes: [String: Int64]; func reload() async; func loadSize(for app: InstalledApp) async }`

- [ ] **Step 1: Write the failing tests**, building fixture folders in a temp directory:

```swift
func test_metadataReadsIdentifier()              // writes a metadata plist with MCMMetadataIdentifier "com.example.app"
func test_metadataMissingPlistIsNil()
func test_listUsesNamesAndMarksSystemApps()      // names ["com.example.app": "Example"], container "com.apple.mobilesafari" -> isSystem true
func test_appsWithoutNameSortAfterNamedOnesByBundleID()
func test_relatedGroups() {
	XCTAssertEqual(relatedGroupIdentifiers(for: "com.example.app", in: ["group.com.example.app", "group.com.example.app.shared", "group.com.example", "group.com.other"]),
		["group.com.example.app", "group.com.example.app.shared", "group.com.example"])
}
func test_sizerCountsNestedFiles()
func test_sizerDoesNotFollowSymlinks()           // a symlink to a large file outside the folder adds nothing
func test_sizerSkipsUnreadableEntries()          // a dangling symlink and a file made unreadable with chmod 000 do not throw
func test_sizerStopsWhenCancelled()              // isCancelled returns true after the first entry, expect CancellationError
```

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement the core types.** `DirectorySizer` uses `FileManager.enumerator(at:includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isSymbolicLinkKey], options: [], errorHandler: { _, _ in true })` and skips symlinks without descending.
- [ ] **Step 4: Run the tests.** Expected: pass.
- [ ] **Step 5: Implement the app side.**
  - `AppNameDatabase` wraps the vendored reader, which finds lsd's store in `Containers/Data/InternalDaemon` and tries its known record layouts.
  - `VLAppIcon` calls `+[UIImage _applicationIconImageForBundleIdentifier:format:scale:]` through `NSSelectorFromString`, and treats the generic placeholder icon as no icon (compare against the placeholder returned for a made-up bundle ID).
  - `AppIconProvider` tries that, then `LSApplicationProxy iconDataForVariant:`, then, only when `Vallum.installedApps.appStoreIcons` is on, `https://itunes.apple.com/lookup?bundleId=<id>`.
  - `InstalledAppsViewModel.reload()` asks the coordinator for `Containers/Data/Application` and `Containers/Shared/AppGroup`, reads the metadata off the main thread and builds the list. Sizes load lazily per row and are cached in memory, keyed by bundle ID and the data folder's modification date.
  - Add the App Store icon switch to the setup page.
- [ ] **Step 6: Commit** `Add installed apps list core`.

### Task 7: Installed segment

**Files:**
- Modify: `Vallum/Views/Library/LibraryView.swift` (third picker tag `2`, labelled `Installed`)
- Create: `Vallum/Views/InstalledApps/InstalledAppsSection.swift`
- Create: `Vallum/Views/InstalledApps/InstalledAppRow.swift`
- Create: `Vallum/Views/InstalledApps/InstalledAppDetailView.swift`

**Interfaces:**
- Consumes: `InstalledAppsViewModel`, `FileAccessCoordinator`, `AppIconProvider` (Tasks 4 and 6).
- Produces: `struct InstalledAppsSection: View { let searchText: String }`, `struct InstalledAppDetailView: View { let app: InstalledApp }`

- [ ] **Step 1: Build the segment.**
  - When no method is enabled, it shows an empty state that explains the feature and has a "Set Up" button leading to Settings > Installed Apps. It probes nothing.
  - Otherwise a banner shows the active method, for example "Data access: blobswap tokens", or "No data access method works" with a link to the setup page.
  - Rows match `LibraryCellView`'s look: icon, name (or bundle ID), then bundle ID and size.
  - The Library search field filters by name and bundle ID. A toolbar menu filters User, System or All, with User as the default.
  - The existing Library empty-state overlay must not cover this segment.
- [ ] **Step 2: Build the detail view.** It shows the name, bundle ID, data folder path, size with a refresh button, and related App Group folders, each with a switch that is off by default and labelled "possibly related". Its actions are Open (`UIApplication.openApp(with:)`) plus the Task 9 actions. Uninstall is present but disabled, with "Needs a pairing connection" until phase 5.
- [ ] **Step 3: Verify on the phone.** Expected: the list fills on the owner's phone through the working route from Task 5. Known apps show names (Safari, plus at least one sideloaded app). Search, the filter and lazy sizes work. Scrolling stays smooth with every row visible.
- [ ] **Step 4: Commit** `Add installed apps segment`.

### Task 8: Data actions core

**Files:**
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/AppDataActions.swift`
- Create: `InstalledAppsCore/Tests/InstalledAppsCoreTests/DataActionTests.swift`

**Interfaces:**
- Produces:
  - `public struct BackupSource: Equatable { public let url: URL; public let archiveName: String }`, where `archiveName` is `"Data"` for the data folder and `"Groups/<group id>"` for App Groups
  - `public enum AppDataActions { public static func clearCaches(in container: URL) throws; public static func clearAllData(in container: URL) throws; public static func backup(_ sources: [BackupSource], bundleID: String, to directory: URL, date: Date) throws -> URL; public static func restore(_ backup: URL, into sources: [BackupSource], safetyDirectory: URL, date: Date) throws -> URL }`. `restore` returns the safety backup's URL. Backups are written to `<directory>/<bundleID>/<yyyy-MM-dd HH.mm.ss>.zip`

- [ ] **Step 1: Write the failing tests** with temp folders laid out like a container (`Documents`, `Library/Caches`, `Library/Preferences`, `tmp`, `SystemData`):

```swift
func test_clearCachesEmptiesCachesAndTmpOnly()
func test_clearAllDataEmptiesDocumentsLibraryTmpButKeepsTheFolders()
func test_clearAllDataLeavesOtherTopLevelItemsAlone()     // SystemData and the metadata plist stay
func test_clearAllDataLeavesSymlinkTargetsAlone()         // a symlink inside Documents to an outside file: the link goes, the target stays
func test_backupRestoreRoundTrip()                        // data plus one group, change files, restore, contents equal the originals
func test_backupSkipsVanishedFiles()                      // a dangling symlink in the folder does not fail the backup
func test_backupNameUsesBundleIDAndDate()
func test_restoreMakesSafetyBackupFirst()                 // the returned safety zip exists and holds the pre-restore files
func test_restoreRollsBackOnFailure()                     // an archive entry that cannot be written makes restore throw, and the folder matches its pre-restore state
func test_restoreRejectsEntriesOutsideTheSources()        // an archive containing "../escape" throws and writes nothing
```

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.** Clearing removes the children of each named folder, never the folder itself, and never resolves symlinks. Backup zips with ZIPFoundation using paths relative to each source under its `archiveName`, and does not follow symlinks. Restore first writes the safety backup, then extracts into a staging folder next to each source, using the same containment checks as `URL.archiveDestination(for:)` in Vallum, swaps the staged folder in, and puts the original back if any step throws.
- [ ] **Step 4: Run the tests.** Expected: pass.
- [ ] **Step 5: Commit** `Add app data actions core`.

### Task 9: Data actions in the app

**Files:**
- Modify: `Vallum/Views/InstalledApps/InstalledAppDetailView.swift`
- Modify: `Vallum/Views/Files/FilesView.swift` (and the view model or row code that deletes, renames and moves)

**Interfaces:**
- Consumes: `AppDataActions`, `BackupSource` (Task 8), `InstalledAppDetailView` (Task 7).
- Produces: `FilesView.init(directoryURL: URL, confirmsChanges: Bool = false)`

- [ ] **Step 1: Add the actions** to the detail view.
  - Browse Data opens `FilesView(directoryURL:confirmsChanges: true)`.
  - Clear Caches, Clear All Data, Back Up and Restore run off the main thread with a progress indicator.
  - Every confirmation names the app, lists the folders covered (the data folder plus any related groups switched on), and reminds the user to close the app first.
  - Clear All Data offers Back Up first.
  - Restore lists the backups found under `Documents/Backups/<bundleID>/`, shows the date and size of the chosen one, and reports where the safety backup went.
  - Errors show the file that failed.
- [ ] **Step 2: Add `confirmsChanges` to `FilesView`.** When it is true, delete, rename and move ask for confirmation first, naming the item. The Files tab itself keeps its current behaviour.
- [ ] **Step 3: Verify on the phone** with a throwaway app the owner agrees to use: back it up, clear its caches, clear all data (the app opens fresh), restore (its data is back), and check that the safety backup exists.
- [ ] **Step 4: Commit** `Add installed app data actions`.

### Task 10: worse_query

**Files:**
- Create: `InstalledAppsCore/Sources/InstalledAppsCore/WorseQueryGate.swift`
- Create: `InstalledAppsCore/Tests/InstalledAppsCoreTests/WorseQueryGateTests.swift`
- Create: `Vallum/Utilities/Access/WorseQuery/` with the vendored `worse_query.h/.m` from forcequitOS/worse_query
- Create: `Vallum/Utilities/Access/WorseQueryAccessProvider.swift`
- Modify: `Vallum/Supporting Files/Feather-Bridging-Header.h`, `README.md`, `license_plist.yml`, `InstalledAppsSetupView.swift`, `FileAccessCoordinator.swift`

**Interfaces:**
- Produces: `public enum WorseQueryGate { public static func isEligible(majorVersion: Int, minorVersion: Int, patchVersion: Int, build: String, appGroups: [String]) -> Bool }`, and `final class WorseQueryAccessProvider: FileAccessProvider`

- [ ] **Step 1: Write the failing tests:**

```swift
func test_ios26UpTo2673IsEligible() {
	XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 7, patchVersion: 3, build: "23H500", appGroups: ["group.x"]))
	XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 7, patchVersion: 4, build: "23H600", appGroups: ["group.x"]))
}
func test_ios27BeforeBeta2IsEligible() {
	XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 2, patchVersion: 1, build: "24B156", appGroups: ["group.x"]))
	XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C5037i", appGroups: ["group.x"]))
}
func test_ios27Beta2AndLaterIsNot() {
	XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C5049d", appGroups: ["group.x"]))
	XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C65", appGroups: ["group.x"]))
}
func test_noAppGroupIsNotEligible() {
	XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 0, patchVersion: 0, build: "23A341", appGroups: []))
}
```

Build strings compare by the leading number, then the train letter, then the trailing number, ignoring any suffix letter.

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement the gate, then the provider.** Read Vallum's App Groups from its own entitlements through `SecTaskCopyValueForEntitlement` (found with `dlsym`), and use the first group for which `containerURL(forSecurityApplicationGroupIdentifier:)` returns a folder. Use the iOS 26 flag set where upstream does. The setup page shows "Not available on this iOS version" or "Needs an App Group in Vallum's signature" when the gate fails, and never calls the exploit then. Add the forcequitOS credit.
- [ ] **Step 4: Run the tests.** Expected: pass.
- [ ] **Step 5: Verify on the phone.** Expected: on iOS 27.3 (24C65) the worse_query section shows "Not available on this iOS version" and nothing calls the container manager.
- [ ] **Step 6: Commit** `Add worse_query access`.

### Task 11: Wording and docs

**Files:**
- Modify: the new views' strings, `Vallum/Resources/Localizable.xcstrings`, `README.md` (a feature entry under "New in Vallum")

- [ ] **Step 1:** Run the humanizer skill over every new user-facing string and the README entry, and keep the `.localized` keys and the string catalog in sync.
- [ ] **Step 2:** Build in CI. Expected: `Core tests` pass and the build succeeds.
- [ ] **Step 3: Commit** `Polish installed apps wording`.
