# SnowDesk for Mac

Download SnowDesk 1.3 free for Apple silicon Macs running macOS 12 or later. The free build runs without a license key.

[Download the Mac ZIP](downloads/SnowDesk-Mac-Apple-Silicon.zip) · [Visit the SnowDesk website](https://snowdesk-mac.remotelute256.chatgpt.site/)

Open the ZIP, drag SnowDesk.app into Applications, then double-click it. No Terminal commands or license key are required. This build is not notarized. If macOS blocks the first launch, follow [Apple’s instructions for opening downloaded apps](https://support.apple.com/en-us/102445).

## Build the Mac app

On an Apple silicon Mac with Xcode Command Line Tools, run:

```sh
cd mac
./build_app.sh
```

The free build is written to `mac/build/SnowDesk.app`. The Mac project is based on [mcverman/SnowDesk](https://github.com/mcverman/SnowDesk).

## Website

The repository root contains the static website and the downloadable ZIP. For GitHub Pages, publish the root directory of the main branch. Support for earlier purchases links to the existing SnowDesk site.
