# Installation Instructions

bro-finance is an iPhone-only app targeting **iOS 26.0 and later**.

*Use the links below to jump to your preferred installation method.*

- [SideStore / AltStore (Recommended)](#sidestore--altstore-recommended)
- [Manual `.ipa` Sideloading](#manual-ipa-sideloading)
- [Build from Source with Xcode](#build-from-source-with-xcode)
- [First Launch & Data Storage](#first-launch--data-storage)

## SideStore / AltStore (Recommended)

The easiest way to install and receive updates on an iPhone is via the **Bro Apps** SideStore / AltStore source.

1. Open **SideStore** (or **AltStore**) on your iPhone.
2. Go to **Sources → `+`** (in AltStore: **Browse → Sources → `+`**).
3. Paste the source URL:
   ```text
   https://raw.githubusercontent.com/LTY526/bro-apps-repo/main/source.json
   ```
4. Find **bro-finance** in the source list and tap **Get** / **Install**.

> [!TIP]
> SideStore refreshes your app signature directly on-device over Wi-Fi without needing a Mac or PC running AltServer.

## Manual `.ipa` Sideloading

If you prefer to sideload manually (for example with **Sideloadly** or **AltStore**):

1. Download the latest unsigned `.ipa` from the [bro-apps-repo Releases](https://github.com/LTY526/bro-apps-repo/releases) page.
2. Connect your iPhone to your Mac or PC and sign/install the `.ipa` with your Apple ID using Sideloadly or AltStore.
3. On your iPhone, open **Settings → General → VPN & Device Management** and trust your developer certificate.

## Build from Source with Xcode

### Requirements
- macOS with **Xcode** supporting **Swift 6.2+** and the **iOS 26 SDK+**
- An iPhone running iOS 26+ (or an iOS 26+ iPhone Simulator)

### Steps
1. Clone the repository:
   ```bash
   git clone https://github.com/LTY526/bro-finance.git
   cd bro-finance
   ```
2. Open `bro-finance.xcodeproj` in Xcode.
3. Select the **bro-finance** scheme and choose your iPhone or simulator.
4. For a physical iPhone, open the **bro-finance** target → **Signing & Capabilities** and select your Apple development team (adjust the bundle identifier if needed).
5. Press **Run** (`⌘R`).

> [!NOTE]
> If you modify [project.yml](project.yml) (e.g., adding files or changing target settings), regenerate the Xcode project with `xcodegen generate` using XcodeGen 2.44+. See [DEVELOPMENT.md](DEVELOPMENT.md) for details.

## First Launch & Data Storage

- A fresh ledger starts with **Bank**, **Wallet**, **Cash**, and **Card** at zero. The initial currency follows your device locale when supported and falls back to **USD**.
- Your ledger is stored locally in Application Support (`ledger.json`) with iOS complete file protection on physical devices.
- Attached receipts live in **Files › On My iPhone › bro-finance › Receipts/YYYY/MM/**.

> [!WARNING]
> Because bro-finance is 100% local-first, uninstalling the app can delete your local ledger and receipts. Export a `.zip` backup under **Settings → Data & Backup** before removing or reinstalling the app.
