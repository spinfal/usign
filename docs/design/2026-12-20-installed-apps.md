# Installed Apps tab

## Why

The owner wants to manage the apps on their own iPhone from inside Vallum. They want to see every installed app, check how much space each one uses, look through and clean up an app's data, back it up, and remove apps they no longer want. Each of these depends on a private iOS route that only works on some devices and iOS versions, so the tab combines several methods and uses whichever ones the current device supports.

## Goals

- A third segment in the Library, next to Downloaded Apps and Signed Apps, called Installed.
- A list of the apps installed on the device: name, bundle ID, and the version and icon when the active method can provide them. It has search and a filter for user apps versus system apps.
- Per-app data actions: show the data size, browse the data folder, clear caches, clear all data, back up the data folder, and restore a backup.
- Uninstall an app.
- Open an app.
- A setup page that shows which methods work on this device, why the others do not, and how to fix them.

## Non-goals

- Offloading apps. No method found can do it.
- Launching apps through developer services. That needs a developer disk image, and `UIApplication.openApp(with:)` already exists.
- Creating pairing files on the device.
- Reading app bundles (Info.plist, binaries) without a pairing connection. No escape reaches them.

## Anti-goals

These would make the feature a failure even if it technically works:
- Deleting or overwriting any app's data or any app without a clear confirmation that names the app and says what will be lost.
- Restoring a backup without first saving a safety backup of the current data.
- Sending bundle IDs or anything else about the user's apps off the device without the user turning that on first.
- Breaking or slowing down anything Vallum already does, such as signing, installing, or the Library's other segments.
- Hammering the escape until iOS stops granting access. Grants are made once and reused.

## Constraints

- Vallum is GPL-3.0. Code reused from WQFiles, hotd0g, blobswap and worse_query is GPL-3.0-or-later, so it can be vendored. Keep each file's license header and credit the authors (lost/lostfnm for hotd0g, kolbicz for WQFiles, rooootdev for blobswap, forcequitOS for worse_query) in the README and the license list. StikDebug and SideStore are AGPL-3.0 and are used as reference only, never copied.
- No forks of submodules. IDeviceKit (khcrysalis/IDeviceKit) stays as it is. Fixes to its behaviour go in Vallum's own code, calling the IDevice C library directly, the same way the Zsign update was handled.
- The owner signs Vallum with their own profiles. Both are for the fixed App ID `69CLAX45N2.app.kangaroo9759.sapphire5599` and carry two App Groups. Vallum is installed as `rip.spin.vallum`, so Vallum's signed application-identifier does not match its bundle ID. Reports about hotd0g tie that mismatch to failures, though in one report it worked anyway.
- Vallum keeps the bundle ID `rip.spin.vallum`. When hotd0g refuses Vallum because of the mismatch, the answer is blobswap: the owner installs blobswap under the profile's App ID, where it can use the same bug, and pastes the tokens it makes into Vallum. Vallum never moves to another bundle ID and never needs a data migration.
- The tab is visible in every build, including the public beta, but it is opt-in. Vallum tries no access method until the user opens the setup page, reads what each method does, and taps to turn it on.
- The owner's phone is an iPhone Duo (iPhone19,4) on iOS 27.3 build 24C65, which is the 27.3 release candidate. Public 27.3 for this model is 24C69.
- Builds happen only in GitHub Actions. On-device testing needs the phone connected over USB.
- iOS 16 is the deployment target. Methods are chosen at runtime by probing, never by a hard-coded version check alone.

## Approaches considered

1. **One tab, a source for each feature (chosen).** The app list comes from the pairing connection when it is set up, and otherwise from a file-access escape plus a reader for iOS's app database. Data actions always use a file-access escape. Icons, versions and uninstall appear when pairing is connected. This needs the most work but works on the owner's phone with no setup, and gets more complete as more methods are available.
2. **Pairing required for the list.** Without pairing, the tab shows only data folders identified by bundle ID, with no names. Less work, but the owner would have to set up pairing and a loopback VPN before the tab is useful.
3. **Data features first, pairing later.** The same end result as 1, delivered in two rounds.

The owner chose approach 1, built in the order of approach 3: the escape side and the name-based list first, pairing second.

## How it works

### Methods

| Method | Gives | Works on | Needs |
|---|---|---|---|
| hotd0g | Read and write access to other apps' data folders, App Group folders, and iOS's app database | iOS 15 to at least 27.3, unpatched as of 2026-12-20 | Vallum signed with an application-identifier matching its bundle ID (likely), and on iOS 18 and 27 a "carrier" bookmark |
| worse_query | The same kind of access | iOS 26.0 to 26.7.3, 27.0 to 27.3 beta 1 | An App Group in Vallum's signature |
| Pasted tokens | The same kind of access, for the folders each token covers | Wherever blobswap works, which is the same bug as hotd0g | blobswap installed under the signing profile's App ID, and the user pasting its tokens into Vallum |
| Pairing connection | The full app list with names, versions and types, icons, uninstall | iOS 17.4 and later with RSD | A pairing file in the RPPairing format and a loopback VPN |

The three file-access methods are interchangeable. Once the user has opted in, Vallum uses the first one that works, in this order: pasted tokens that still cover the needed folder, hotd0g in Vallum itself, worse_query. It remembers which one worked, keyed by the iOS build and Vallum's signature, and probes again when either changes. blobswap uses the same bug as hotd0g, so it helps when Vallum's signature is the problem but not once Apple fixes the bug. On the owner's phone, pasted tokens are expected to be the main route.

Tokens are stored in Vallum's settings and consumed once per launch. The setup page shows each token's folder and whether it still works, since nobody has confirmed whether blobswap tokens survive a reboot.

### Opt-in

Nothing runs before the user opts in. The setup page explains in plain words that these methods use unpatched iOS bugs, that they give Vallum access to other apps' data on this device only, and that the Siri service hotd0g relies on can stop answering until the phone restarts. Each method has its own switch. Turning a method off releases its grants and stops Vallum from trying it.

### Where each piece of information comes from

- **App list.** With pairing: InstallationProxy, which is authoritative. Without pairing: each data folder's `.com.apple.mobile_container_manager.metadata.plist` gives its bundle ID, and iOS's app database (lsd's `.csstore`, read through the escape) gives display names. WQFiles' `WQLaunchServices.m` reads that database. It tries several known record layouts and keeps the one that matches the most folders, and it has a built-in table of names for Apple apps. Apps that have no data folder do not appear without pairing.
- **Icons.** With pairing: SpringBoardServices. Without: UIKit's private `_applicationIconImageForBundleIdentifier:format:scale:` with placeholder detection, then `LSApplicationProxy iconDataForVariant:`. An App Store lookup by bundle ID is available as a setting that is off by default, because it sends bundle IDs to Apple. Otherwise a generic icon.
- **Version.** With pairing only. The app database reader has no version field.
- **Data size.** By walking the app's data folder through the escape, off the main thread, with results cached and refreshed on demand.
- **What counts as an app's data.** The app's data folder, plus App Group folders that are known to belong to it. With pairing, the app's entitlements name its App Groups. Without pairing, App Group folders whose identifier looks related (for example `group.com.example.app` for `com.example.app`) are shown separately as "possibly related", and the user chooses whether to include them in a size, backup or clear. Nothing outside the data folder is cleared or backed up without the user choosing it, and every confirmation lists the folders it covers.
- **Installed or offloaded.** From whether the app's executable exists, when the source can tell.

### Actions

- **Browse data** opens the app's data folder in Vallum's existing Files browser (`FilesView(directoryURL:)`). For folders that belong to another app, the browser asks for confirmation before any delete, rename or move.
- **Clear caches** empties `Library/Caches` and `tmp`.
- **Clear all data** empties `Documents`, `Library` and `tmp`. It asks for confirmation, names the app, and suggests a backup first.
- **Back up** zips the data folder into Vallum's Documents under `Backups/<bundle ID>/<date>.zip`, using the same zip code as the rest of Vallum.
- **Restore** shows what will change, saves a safety backup of the current data, then replaces the data folder with the backup's contents.
- **Uninstall** only works with pairing. It uses the InstallationProxy uninstall over RSD with a confirmation. Without pairing the button explains what is needed.
- **Open** uses the existing `UIApplication.openApp(with:)`.

Destructive actions warn that the app should be closed first, because an app that is running can rewrite its data while Vallum works on it.

### Pairing fixes needed (phase 5)

Vallum's IDeviceKit has never run its list, icon or uninstall calls. Research found these problems on iOS 27:
- Uninstall has no RSD path.
- The RSD tunnel helper makes a single attempt and can get stuck in a restart state.
- The RemotePairing port is hard-coded to 49152, but iOS 27.3 can use another port, such as 50022.
- Since iOS 27.2 the device remembers the handshake UUID of the last RSD peer. A different UUID closes the services. The idevice fix for this is newer than the v0.1.57 library IDeviceKit pins, so this may need a newer IDevice library, which is the one place this design might have to touch IDeviceKit. Phase 5 starts by checking whether the pinned version works on the device at all.
- App info decoding drops apps whose `UIRequiredDeviceCapabilities` is a dictionary.
- The Tunnel & Pairing page links to LocalDevVPN, which Apple has removed from the App Store.

These fixes are written in Vallum's own code against the IDevice C library, not in the submodule. Moving the IDeviceKit submodule to a newer upstream commit is allowed, the same as the Zsign update, but forking it or carrying local patches is not.

Vallum keeps a single pairing connection, shared by the existing IDevice install method and the new tab, so the two never replace each other's handshake. The install method moves onto it only once it passes the same install tests as today.

The Tunnel & Pairing page's LocalDevVPN link is replaced with setup steps for a loopback VPN that still works, such as the Clash Mi loopback profile StikDebug documents.

## Interface

- **Library.** The segment control gets a third option, Installed. The list uses the same row style as the other segments: icon, name, then bundle ID with version or size. A small banner at the top says which methods are active, for example "Data access: hotd0g. Pairing: not set up", and links to the setup page. Tapping a row opens a detail view with the app's information and the actions above. Search filters by name and bundle ID. A filter menu switches between user apps, system apps and all.
- **Settings > Installed Apps.** A setup page listing each method with its state (working, not available on this iOS, needs setup, failed with a reason), plus:
  - the carrier folder setup for hotd0g, tried automatically first and offered as a folder picker if that fails
  - a field to paste tokens, with the list of folders they cover
  - a link to Tunnel & Pairing
  - the App Store icon lookup switch
  - a "Restart your device" hint when the Siri service that hotd0g uses stops answering, because only a restart fixes that

## Build order

Each phase ends with something testable on the owner's phone.

1. **File access and diagnostics.** The token store and paste field, the hotd0g grant code with its carrier setup, and the opt-in setup page showing each method's state. Test on the owner's phone: hotd0g in Vallum as installed today, and tokens made by blobswap installed under the profile's App ID. Phase 1 is done when Vallum can list `Containers/Data/Application` on the owner's phone through either route. If neither works, pairing (phase 5) moves to the front and the data features wait.
2. **App list without pairing.** Container metadata for bundle IDs, the app database reader for names, the private icon API, and sizes. Add the Installed segment with the list, search and filter.
3. **Data actions.** Browse, clear caches, clear data, back up, restore.
4. **worse_query.** Gated on the iOS build and on an App Group being present in Vallum's signature.
5. **Pairing.** The fixes above, then the authoritative list, icons, versions and uninstall, merged with the escape data by bundle ID.

## Risks

- Apple can fix hotd0g in any update. The tab must say clearly when no data access method works, and still list apps through pairing if that is set up.
- The signature mismatch on the owner's phone may block hotd0g. Phase 1 tests this first.
- The owner's phone is on the 27.3 release candidate. hotd0g is reported working on it, but some iPhone Duo owners on this exact build saw errors with a different app.
- The app database layout changes between iOS builds. When the reader cannot match a layout, the list still shows bundle IDs, just without names.
- The Siri service that hotd0g uses can get stuck and refuse every request until the device restarts.
- iOS limits how many sandbox extensions one app can hold. Grants are made once per launch and reused, never in a view refresh.

## Left to the builder

- The exact layout of the detail view and setup page, following the style of Vallum's existing Settings and Library screens.
- How size results are cached and when they refresh.
- How the vendored Objective-C is split into files and exposed to Swift, through the existing bridging header.
- Wording of the messages, run through the humanizer before release.

## Sources

- hotd0g: https://github.com/lostfnm/hotd0g (the original write-up and proof of concept, GPL-3.0)
- WQFiles: https://github.com/kolbicz/WQFiles (`WQHotdog.m` for grants and the carrier, `WQAccess.m`, `WQLaunchServices.m` for the app database, GPL-3.0-or-later)
- blobswap: https://github.com/rooootdev/blobswap (the helper that makes tokens, GPL-3.0)
- placard: https://github.com/LinkPass888/placard (`SandboxTokenStore.swift`, a reference for storing and consuming pasted tokens)
- Facet: https://github.com/huami1314/Facet (another hotd0g and token consumer, reference)
- worse_query: https://github.com/forcequitOS/worse_query (GPL-3.0-or-later)
- idevice: https://github.com/jkcoxson/idevice (the C library behind IDeviceKit, MIT)
- StikDebug: https://github.com/StikDebug/StikDebug (reference for RSD tunnels on iOS 27 and loopback VPN setup, AGPL-3.0, not copied)

Pin each vendored file to a specific commit and record it in the file header.
