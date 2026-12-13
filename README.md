# Androvia

**English** · [简体中文](docs/README.zh-CN.md)

Run Android 17 on your iPhone or iPad. Built on [Kernarium and Andarium](https://github.com/imxieyi/Kernarium), Androvia supports touch input, separate system images, data snapshots and Lineage Recovery.

**[Download the latest release](https://github.com/zhangchengzezcz/Androvia/releases/latest)** · [Installation and renewal](DesktopLink/README.md) · [Build guide](Andarium/Androvia.md) · [Credits](Andarium/致谢.md)

## AltStore Classic

In AltStore Classic, open **Browse → Sources → +** and paste this address. Confirm that the source lists Androvia. If you installed with Androvia Link, keep using Link for updates to preserve your app data.

<https://raw.githubusercontent.com/zhangchengzezcz/Androvia/main/sideload/source.json>

## Choose your downloads

Get the IPA and the desktop tool from the same release. Androvia Link checks the SHA-256 digest of the original IPA before signing.

| Device | Download | Requirements |
| --- | --- | --- |
| iPhone or iPad | `Androvia.ipa` | iOS or iPadOS 26 or later with Metal 4 support |
| Apple silicon Mac | `Androvia-Link-…-macOS-arm64.dmg` | macOS 26 or later. Open the disk image and drag the app to Applications. |
| Windows PC | `Androvia-Link-…-Windows-x64.exe` | Windows 11 x64 with Apple Devices drivers. Run the installer. |

The Mac app has not been notarized. The Windows installer has no publisher signature. Verify the checksums in the release before opening either file. Apple Account authentication uses a third-party Anisette service. Review the [privacy notes](DesktopLink/README.md#隐私和范围) before signing in.

## First launch

1. Connect your device over USB and trust the computer. In Androvia Link, select the device and the original IPA, then sign and install the app. Other sideloading tools must support the required memory entitlements.
2. Open Androvia and choose the base image or the Google Play edition. Set the memory and storage for your virtual machine. The base image boots offline.
3. Start Android. For the Google Play edition, you can skip account setup and sign in through the Play Store once you reach the home screen.

**Back up before updating.** Install over the existing app using the same signing tool, account and team. Uninstalling first can erase your data. Androvia and Andarium use separate app sandboxes.

## Install Google apps

Androvia supports [MindTheGapps 17.0.0 · ARM64 · 20261127_104311](https://github.com/MindTheGapps/17.0.0-arm64/releases/tag/MindTheGapps-17.0.0-arm64-20261127_104311). Download it in the app or save the original ZIP to Files without extracting it. Allow at least 3 GB of free space for assembly in addition to the virtual data disk.

1. Choose **Install from Files** during setup. For an existing VM, shut down Android first, then open **System Recovery and Installation → Install from Files**.
2. Select the ZIP, verify its source and slide to confirm. Keep Androvia in the foreground while it verifies the package and assembles the image.
3. Switch to **LineageOS 24 · Google Play**, then create or start the VM.

Androvia assembles the image once. You can boot normally without Recovery, Root or Magisk. Google components are obtained separately and remain subject to their own licenses. Do not redistribute images containing them.

## Everyday use

| Feature | How it works |
| --- | --- |
| Brightness | On iPhone, the Android slider controls the display in manual mode. Automatic mode follows iOS. Leaving the VM restores the previous brightness unless you changed it in Control Center. |
| Screen layout | Android stays below the top safe area by default. If you previously enabled full screen, choose the bottom-edge layout and restart the VM. |
| Backups and rollback | Each image has a separate data disk. Snapshots restore instance data only. Shut down to switch images. If a trial boot fails to complete, reopening Androvia reverses the switch. |
| Boot lock | Optionally restrict startup to trusted base and Google Play images and disable Root boots. Turning off the lock requires system authentication. |
| JIT | Request StikDebug from the home screen or use the [USB tool](DesktopLink/README.md#usb-开启-jit). Reattach after the app process exits. iOS and signing entitlements determine available memory. |

### Google Play compatibility

Androvia verifies signatures and system disk hashes. Android still reports `orange / unlocked`. Registering a GSF ID does not confer Play Protect certification. Check boot status under **Settings → Advanced → Google Play and device registration** or follow Google's [Play Integrity testing guide](https://developer.android.com/google/play/integrity/additional-tools).

Google Play may filter apps by device compatibility. Google Wallet contactless payments are unavailable in the VM. Use [Find Hub on the web](https://www.google.com/android/find/) to manage supported devices on your account.

## Development and licensing

[Build and verify Androvia](Andarium/Androvia.md) · [Host architecture](docs/architecture.md) · [Android images](android/lineage-24/README.md) · [Testing](docs/testing.md)

Thanks to **Yi Xie (imxieyi)**, the Kernarium and Andarium communities, and [all upstream projects and contributors](Andarium/致谢.md). Androvia is an independent project unaffiliated with Apple, Google or the upstream authors.

Androvia is licensed under [GPL-2.0-or-later](LICENSE). Individual files carry their own SPDX identifiers. See [licensing details](LICENSES/README.md).
