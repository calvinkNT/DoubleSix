
# DoubleSix

Runs **iOS 6.1.4** on an **iPhone 6** (iPhone7,2). The **iPhone 6 Plus** (iPhone7,1) is not supported.

This repo carries only DoubleSix's own files and the differences from Apple's firmware. Your Mac downloads Apple's iOS 6.1.4 (iPhone5,1) and iOS 10.2.1 (iPhone7,2) itself and rebuilds the system from them. No Apple firmware is redistributed.

## Requirements

- A Mac (Intel or Apple silicon) with macOS 11 or newer and 15GB of free disk space
  - 15GB disk space is only required for installation. After installation, all unneeded files are deleted
- `DoubleSix.dmg` from [Releases](https://github.com/calvinkNT/DoubleSix/releases/latest)
- [checkra1n](https://checkra.in)
- A USB-A to Lightning cable

## Installation

Perform a backup before installation if you'd like, as **all data is erased**.

### 1. Restore to iOS 12.5.8

1. Turn off Find My iPhone
2. Restore via iTunes/Finder
3. Set the phone up over Wi-Fi
4. Skip passcode and Apple ID
5. Unlock, connect via USB, and trust computer

### 2. Jailbreak with checkra1n

Installing Cydia is not needed. Once checkra1n reboots your phone, wait a few moments for the checkra1n app to pop-up on your homescreen before proceeding with DoubleSix.

### 3. Run DoubleSix

1. Open `DoubleSix.dmg` and drag DoubleSix to Applications.
2. Launch DoubleSix
3. With the phone on, unlocked, trusted, and plugged in, press **Install** and follow the steps.

If it stops mid-way, open DoubleSix again and choose the step it named under **Continue from Step**.

### 4. Finish on-device

1. Join Wi-Fi and [install certificates](http://tlsroot.litten.ca).
2. For Siri, turn it on in Settings > General > Siri.
3. For GPS, turn on Settings > Privacy > Location Services. The first fix outside can take 15 minutes to begin working.

## Booting

The boot is tethered: after every power-off, open DoubleSix and press **Just Boot**.

Keep the `DoubleSix` folder in your home folder. It has the boot files and your phone's own Siri, push and GPS files, which only a restore to iOS 12 brings back. You can delete the boot files in the app in the menu bar. Deleting the `~/DoubleSix` folder or the boot files will make the tool redownload the boot files once "Just Boot" is selected.

## Functionality

### Non-functional
Cellular, passcode (anything SEP-related), HDR photos

### Functional

-  GPU Acceleration
-  Touch
-  Home, Power, volume buttons, silent switch and vibration
-  Gyroscope and Accelerometer
-  Front & back cameras
-  Flash
-  Sound/Speakers
-  Siri
-  Wi-Fi, including networks in WPA2/WPA3 mixed mode (see [Wi-Fi networks](#wi-fi-networks))
-  Bluetooth pairing and Bluetooth LE accessories
-  USB
-  GPS, location over Wi-Fi, compass
-  Push (the phone connects to APNS)

Care was taken for tweak compatibility as well. The list of fully working tweaks that I've tested is quite long, and almost all of them had no issues other than minor UI bugs. Same with apps + games. If you encounter an issue with an app crashing or a tweak not functioning, please make an issue on GitHub and I'll resolve it.

Unlike other Skeuse-related projects, the user is only left with Cydia and Veteris installed after DoubleSix finishes.

### Veteris

The App Store no longer works on iOS 6, so [Veteris](http://www.veteris.victorlobe.me/), a community app store for old versions of iOS, is preinstalled ([`src/add_veteris.py`](src/add_veteris.py)). It stays installed after a reboot, and can be removed in Cydia like any package.

To install apps, Veteris also asks for AppSync Unified. DoubleSix does not include it: install it from Cydia, turn the phone off, then press **Just Boot** in DoubleSix.

Veteris is made and run by other people. DoubleSix has no part in what it offers. This has not been tested on a phone yet.

### Wi-Fi networks

iOS 6 refuses a network as soon as it offers a kind of login newer than WPA2, even when WPA2 is offered too. The installer patches `/usr/sbin/wifid` so that it picks the newest login it knows instead ([`src/patch_wifi.py`](src/patch_wifi.py)). This is checked on Apple's code in an emulator (`tools/test_wifi.py`), and works on an iPhone 6.

| Router setting | Works |
| --- | --- |
| WPA2, WPA/WPA2 | Yes, as before |
| WPA2/WPA3 mixed (also called "transition"), WPA2 with 802.11r | Yes |
| WPA3 only | No. The iPhone 6's Wi-Fi chip has no WPA3, with any version of iOS |
| "Protected Management Frames" (802.11w): required | No. Set it to optional |
| 6GHz | No. The iPhone 6 has 2.4GHz and 5GHz only |

If your router is set to WPA3 only, choose the mixed mode, or turn on a guest network with WPA2.

Other iPhones, iPads and iPods with a jailbroken iOS 6 can have the same as a tweak, Wi-Fi Fix for iOS 6 ([`src/wifi`](src/wifi)). DoubleSix does not need it.

## License

GPL-2.0-or-later (see `LICENSE`). Based on Skeuse by KiwiOnGit; contains no Apple firmware. `tweak/skeuse` and `src/skeuse/` hold unchanged Skeuse source files. The video player contains FFmpeg (LGPL-2.1-or-later).

### Other people's programs

DoubleSix doesn't redistribute Apple's firmware, Cydia or most of the tools it uses.

Downloaded files:
- Cydia, Cydia Substrate, PreferenceLoader and their packages (bash, tar, OpenSSL and others), and Veteris: [`files/packages.txt`](files/packages.txt)
- The Mac tools (irecovery, img4tool, libimobiledevice and others): [`files/mactools.txt`](files/mactools.txt)

What DoubleSix does include is listed with its license in [`app/NOTICE.txt`](app/NOTICE.txt). The license texts are in [`licenses/`](licenses). The source code of FFmpeg and pylzss (both LGPL) is in [`sources/`](sources).

## Attribution

**KiwiOnGit**: [Skeuse](https://github.com/KiwiOnGit/Skeuse)

**nickshanks347**: Skeuse's iPhone 6S port
