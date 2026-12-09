# Unbox

**Say hello to Unbox 2.0.** A toolbox for Xbox and Xbox 360 game files that runs entirely on your iPhone. No PC, no cables, no accounts.

<!-- Drop a screenshot or two here: ![Unbox](screenshot.png) -->

## What's in 2.0

**Home**
- Extract Xbox and Xbox 360 ISOs with the original folder structure
- Works on a **.zip** with an ISO inside, and you can queue several files at once
- **Convert to ZAR**: turns an ISO into a compressed `.zar` archive (zstd) that Xenia Canary can load, with an option to skip `$SystemUpdate`
- Live progress ring, recent activity and one-tap "Open in Files"

**Tools**
- **ISO Info**: title ID, media ID, version, layout and contents of an ISO
- **ZAR Extractor**: unpack or verify a `.zar` archive
- **STFS Browser**: open title updates, DLC and saves, and extract their files
- **File Identifier**: detects NES, Game Boy, GBA, DS, N64, GameCube/Wii, Mega Drive, disc images and more
- **Hash Checker**: CRC32, MD5, SHA-1 and SHA-256 with a compare box
- **Hex Viewer**: browse the raw bytes of any file
- **Patch Applier**: IPS, BPS and UPS patches
- **Unzip**, **Split & Join** and a **Library** to manage everything Unbox has saved

**Everything else**
- Floating tab bar, six accent colors, animated intro with sound, ambient music
- Settings for sound, haptics, compression level, keeping the screen awake and more

## Get it

1. **Download it:** grab the ready-made IPA from the [Releases](../../releases) page
2. **Build it yourself:** follow [the steps below](#build-it-yourself-no-mac-needed). No Mac needed

## Install

Either way you end up with an **unsigned IPA**, so you need to sideload it with [AltStore](https://altstore.io), [SideStore](https://sidestore.io) or [Sideloadly](https://sideloadly.io). They sign it with your own Apple ID.

- A free Apple ID means the app expires after **7 days**
- Needs iOS 15 or newer
- After installing, go to **Settings → General → VPN & Device Management** and trust your Apple ID

It should also run in LiveContainer. If **Choose ISO** does nothing there, turn on **Fix File Picker** in the app's LiveContainer settings.

## Build it yourself (no Mac needed)

1. Fork or copy this repo
2. Open the **Actions** tab and run **Build Unbox**
3. When it finishes, download **Unbox-ipa** from the run's Artifacts
4. Unzip it and sideload `Unbox.ipa`

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`, and the workflow lives in `.github/workflows/main.yml`.

## Notes

- Meant for backups of games you own
- It's still young. If something breaks, open an issue and tell me what happened
- Not affiliated with Microsoft. Xbox and Xbox 360 are trademarks of Microsoft
- The music and intro sound are loops I generated myself

## Credits

Built with SwiftUI and [zstd](https://github.com/facebook/zstd).
