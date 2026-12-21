<img src="Vallum/Resources/Assets.xcassets/AppIcon.appiconset/vallum-light.png" height="200">

# Vallum
[![GitHub Release](https://img.shields.io/github/v/release/spinfal/vallum?include_prereleases&style=for-the-badge&color=3c94fc)](https://github.com/spinfal/vallum/releases/tag/beta)
[![GitHub Downloads (all assets, all releases)](https://img.shields.io/github/downloads/spinfal/vallum/total?style=for-the-badge&color=6bc563)](https://github.com/spinfal/vallum/releases)

Vallum is an iOS app signer with iPhone Duo support.

It is a fork of [Ksign](https://github.com/nyasami/ksign) by Nyasami, which is itself based on [Feather](https://github.com/claration/Feather) by khcrysalis (samara). Almost everything Vallum can do comes from their work. Vallum adds iPhone Duo support and a few changes of its own.

## Features

### New in Vallum
- **iPhone Duo support.** Vallum is built with the iOS 27 SDK, so it fills the Duo's inner display instead of being letterboxed. On the inner display the tab bar becomes a sidebar, and Settings and the Library use two columns. Folding and unfolding keeps your place.
- **Force iPhone Duo Full Screen.** A signing option that rewrites an app to say it was built for iOS 27.1, so it fills the inner display too. Apps that were not made for large screens may look stretched or break, so it is off by default.
- **Fully Local installs.** Vallum can create its own local certificate authority. Once you install and trust that certificate, apps install from a server running on the device itself.
- **Installed Apps.** A Library tab that lists the apps on the device and lets you browse, back up, restore and clear their data. It reaches that data through iOS bugs (hotd0g, worse_query, or tokens from blobswap), so it is off until you set it up in Settings > Installed Apps.

### From Ksign and Feather
- Sign apps with your own `.p12` and `.mobileprovision` certificates, with a revoke check for each certificate.
- Bulk signing and bulk installing.
- Inject tweaks: `.dylib`, `.deb`, `.framework` and `.bundle` files, with a custom injection path and optional injection into app extensions. Substrate can be replaced with ElleKit.
- Change the app name, bundle id, version, icon and entitlements, remove things like supported devices or URL schemes, and more.
- Force the iOS 26 Liquid Glass design on an app, or try to turn it off.
- Install with Semi Local, Fully Local or idevice (with a pairing file).
- Browse AltStore sources and download apps from them.
- A file manager with archive extraction and plist, text and hex editors.
- Logs, so you can see what happens while signing and installing.

## Download
Download `Vallum.ipa` from the [beta release](https://github.com/spinfal/vallum/releases/tag/beta) and sideload it with the tool you already use.

Vallum needs iOS 16.0 or later.

## Help
Report bugs and request features in the [issues](https://github.com/spinfal/vallum/issues).

You can also join the [Discord server](https://out.spin.rip/discord).

Please do not report problems with Vallum to Ksign or Feather. Vallum is a separate fork, and bugs in it may not exist upstream.

## Credits
- [Ksign](https://github.com/nyasami/ksign) by Nyasami, the app Vallum is forked from. If you like Vallum, please [support Ksign](https://github.com/sponsors/nyasami).
- [Feather](https://github.com/claration/Feather) by khcrysalis (samara), the app Ksign is based on.
- Khoindvn, product manager of Ksign.
- [Zsign](https://github.com/khcrysalis/Zsign-Package) and [IDeviceKit](https://github.com/khcrysalis/IDeviceKit), packaged by khcrysalis.
- [idevice](https://github.com/jkcoxson/idevice) by jkcoxson.
- [hotd0g](https://github.com/lostfnm/hotd0g) by lost (lostfnm), the iOS bug the Installed Apps tab can use to reach app data.
- [WQ Files](https://github.com/kolbicz/WQFiles) by kolbicz, whose hotd0g code Vallum uses.
- [worse_query](https://github.com/forcequitOS/worse_query) by forcequit, for iOS 26 and early iOS 27.
- [blobswap](https://github.com/rooootdev/blobswap) by rooootdev, which makes the tokens the Installed Apps tab can use.
- ElleKit by Évelyne Bélanger.
- Everyone who translated Ksign and Feather.

## License
Vallum is licensed under the GNU General Public License v3.0, the same as Ksign and Feather. See [LICENSE](LICENSE).

Some parts come with their own licenses:
- ElleKit is under the BSD 3-clause license. See [LICENSE_ELLEKIT](LICENSE_ELLEKIT).
- The [Zsign](Zsign/LICENSE) and [IDeviceKit](IDeviceKit/LICENSE) submodules are under the MIT license. Zsign also includes code from LiveContainer under the Apache License 2.0. See [LICENSE_LC](LICENSE_LC).
- [AltSourceKit](AltSourceKit/LICENSE) and [NimbleKit](NimbleKit/LICENSE) are under the MIT license.
- The code from WQ Files in `Vallum/Utilities/Access/WQFiles`, including its hotd0g port, and worse_query in `Vallum/Utilities/Access/WorseQuery` are under the GNU General Public License v3.0 or later.

## Disclaimer
Vallum is maintained and released only here on GitHub. There is no Vallum website outside this repository. Avoid other sites that offer Vallum downloads, as they are often malicious.
