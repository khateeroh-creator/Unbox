# Unbox

**Say hello to Unbox.** A tiny iPhone app that cracks open Xbox and Xbox 360 ISOs and drops the files into the Files app. No PC, no cables, no fuss.

I wanted to look inside a game dump while away from my computer and couldn't find anything simple on iOS, so I built this. It does one thing, and I tried to make that one thing feel nice.

<!-- Drop a screenshot or two here: ![Unbox](screenshot.png) -->

## What it does

- Pick an ISO from the Files app and it extracts everything, keeping the original folder structure
- Works on a **.zip** with an ISO inside too, no need to unzip it first
- **Convert to ZAR**: turns an ISO into a compressed `.zar` archive (zstd) that Xenia Canary can load
- Handles regular Xbox ISOs (XDVDFS) and full Xbox 360 dumps by checking the usual game-partition offsets
- Reads the file in small chunks, so a multi-gigabyte ISO shouldn't blow up your RAM
- Live progress ring that shows the current file and how many are done
- Quiet ambient loop in the background. There's a speaker button in the corner to mute it, and it remembers your choice
- Doesn't interrupt your own music and follows the silent switch

## What it doesn't do

It extracts ISOs and converts them to ZAR. It won't rebuild, patch or convert to other formats (no Games on Demand yet), it can't open existing `.zar` files, and it doesn't touch STFS packages. It's meant for dumps of games you own.

It's also early. I've kept it small on purpose, and things will break. If one does, open an issue and tell me what happened.

## Get it

You've got two options:

1. **Download it:** grab the ready-made IPA from the [Releases](../../releases) page
2. **Build it yourself:** follow [the steps below](#build-it-yourself-no-mac-needed). No Mac needed, and you end up with the exact same app

## Install

Either way, you end up with an **unsigned IPA**, so you need to sideload it. Any of these will sign it with your own Apple ID:

- [AltStore](https://altstore.io)
- [SideStore](https://sidestore.io)
- [Sideloadly](https://sideloadly.io)

Open the IPA in one of those (whether it came from Releases or your own build) and install it. A few things to know:

- A free Apple ID means the app expires after **7 days**, and you'll need to re-sign it
- Need iOS 15 or newer
- After installing, go to **Settings → General → VPN & Device Management** and trust your Apple ID

### LiveContainer

It should run in LiveContainer too, but I haven't confirmed it. If **Choose ISO** does nothing there, turn on **Fix File Picker** in the app's LiveContainer settings. Files may end up inside LiveContainer's own folder in the Files app. Let me know how it goes.

## Using it

1. Open Unbox and tap **Choose ISO**
2. Pick your `.iso` from the Files app
3. Wait for the ring to fill up
4. Open **Files → On My iPhone → Unbox**, where your extracted folder is waiting

## Build it yourself (no Mac needed)

The whole thing builds on GitHub's Mac runners, so you can make your own IPA from your phone:

1. Fork or copy this repo
2. Open the **Actions** tab and run **Build IPA**
3. When it finishes, download **XisoExtract-ipa** from the run's Artifacts
4. Unzip it and sideload the IPA

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`, and the workflow lives in `.github/workflows/build.yml`.

## How it works

Xbox discs use a filesystem called XDVDFS. Unbox looks for the `MICROSOFT*XBOX*MEDIA` marker at the known partition offsets, reads the directory tree, and copies each file out in 1 MB pieces. It's about 150 lines of Swift, so it's easy to read if you're curious.

## Contributing

Bug reports, ideas and pull requests are all welcome. If you test it on a weird ISO and it breaks, that's the most useful thing you can send me.

## Credits

Built with SwiftUI. The music is a loop I generated myself, so there's nothing copyrighted in the app.

Not affiliated with Microsoft. Xbox and Xbox 360 are trademarks of Microsoft.
