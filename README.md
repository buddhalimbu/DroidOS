# DroidOS

DroidOS is an iPhone app that downloads Android (or takes your own image) and runs it on the iPhone itself, fully offline.

- **Library:** download LineageOS (Android) builds made for virtual machines.
- **Import:** bring your own `.zip` (UTM bundle), `.qcow2`, `.img` or `.iso`.
- **Set up:** choose RAM, CPU cores, storage and screen.
- **My Devices:** start, stop and remove your Android devices.
- **Running:** Android on screen with Back, Home, Recents, Keyboard and Rotate.

## How it works

iOS does not let apps use the iPhone's virtualization chip, and only allows JIT when a sideload tool turns it on. DroidOS therefore runs Android through QEMU's threaded interpreter ("slow mode"). Android boots slowly and light apps work best. Games will lag.

The engine is QEMU, built for iOS with UTM's open-source build scripts (see `engine/NOTICE`). The app shows QEMU's screen through a small built-in VNC client on `127.0.0.1`.

## Building

GitHub Actions builds everything on macOS runners:

1. **Engine** (`.github/workflows/engine.yml`) builds QEMU and its libraries for iOS. It is slow (hours) and is cached, so it only reruns when `engine/` changes.
2. **App** (`.github/workflows/app.yml`) builds the SwiftUI app with XcodeGen and packs an unsigned `DroidOS.ipa`, adding the cached engine when it exists.

Download `DroidOS-ipa` from the App run's Artifacts and install it with a sideload tool (SideStore, AltStore, Sideloadly or similar), which signs it with your Apple ID.

## Licenses

DroidOS bundles QEMU (GPL-2.0) and other open-source libraries. The engine build scripts come from UTM (Apache-2.0). See `engine/NOTICE`.
