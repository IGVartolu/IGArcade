# IG Arcade

A console-style game launcher for iPhone and iPad (iOS 26+), with Liquid Glass styling and controller support.

## Features (v1)
- **Four interfaces**, chosen in Settings or from the top-bar button:
  - Console carousel: big centred cover with a blurred backdrop
  - Library: sidebar, search and a dense cover grid
  - Hero and rows: continue-playing banner with shelves
  - List and detail: handheld-console style list with a detail panel
- **Three backgrounds** in Settings: game screenshot (per-game image, slow zoom), colour ambience (colours from the cover), neon grid
- **Launching** without the Shortcuts flash: app ID (direct, experimental, sideload only), then URL scheme, then Shortcut
- **App Store search** when adding a game: fills in app ID, cover and background image
- **Backup**: export and import all games, images, stats and settings as one JSON file
- **Video previews**: the selected game's App Store preview or your own video plays muted and looping behind the UI, with fades; falls back to artwork
- **Game detail screen**: large artwork, playing preview, platform, genre, description, screenshots, last played, launches, favourite
- **Ambient effects and sounds**, **Game of the Day**, **startup animation**, adjustable animation intensity
- **Media and storage**: automatic App Store media, cache size and clearing; Low Power Mode pauses previews
- **Tabs**: All Games, Favourites, Recent and Most Played
- **Launching**: each game runs an iOS Shortcut (`shortcuts://run-shortcut?name=…`) that opens the app
- **Covers**: choose from Photos or Files (downscaled and stored on the device)
- **Controller** (PlayStation, Xbox, MFi): D-pad/stick to move, A play, B close, Y edit, X add, L/R tabs, Menu settings
- All data stays on the device (SwiftData)

## Adding a game
1. Open the Shortcuts app and tap **+**.
2. Add the **Open App** action and choose the game.
3. Name the shortcut, e.g. `Minecraft`.
4. In IG Arcade tap **+**, enter the name (and the shortcut name if it's different), and pick a cover.

## Building the unsigned IPA (no Mac needed)
The GitHub Actions workflow in `.github/workflows/build.yml` builds the app on a macOS runner:

1. Create a new GitHub repository and upload this whole folder, including the `.github` folder.
2. The build starts on every push to `main`. You can also start it from **Actions → Build unsigned IPA → Run workflow**.
3. When it finishes, open the run and download the **IGArcade-unsigned-ipa** artifact. It downloads as a .zip, so unzip it to get `IGArcade-unsigned.ipa`.
4. Import the IPA into FlareStore and sign it there.

The workflow runs on `macos-latest` and selects the newest Xcode on it. The app needs Xcode 26 (iOS 26 SDK).

## Building in Xcode (on a Mac, no XcodeGen)

Open `IGArcadeXcode.xcodeproj`, choose **Any iOS Device (arm64)** and press **Product → Build**. It builds unsigned in Release and writes `build/ipa/IGArcade-unsigned.ipa` (and a copy on the Desktop). Version numbers live in both `project.yml` and this project, so keep them in step.

## Project layout
- `project.yml`: XcodeGen spec; the Xcode project is generated during the build
- `IGArcade/App`: app entry point
- `IGArcade/Models`: `Game` (SwiftData)
- `IGArcade/Controller`: GameController input handling
- `IGArcade/Views`: Home, Carousel, Grid, Editor, Settings, shared components
