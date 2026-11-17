# IG Arcade

A console-style game launcher for iPhone and iPad (iOS 26+), with Liquid Glass styling and controller support.

## Features (v1)
- **Home screen**: carousel (console style) or grid, switchable from the top bar or Settings
- **Tabs**: All Games and Recent (most recently played first)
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

If the runner `macos-26` isn't available, change `runs-on` to the newest `macos-*` image that ships Xcode 26.

## Project layout
- `project.yml`: XcodeGen spec; the Xcode project is generated during the build
- `IGArcade/App`: app entry point
- `IGArcade/Models`: `Game` (SwiftData)
- `IGArcade/Controller`: GameController input handling
- `IGArcade/Views`: Home, Carousel, Grid, Editor, Settings, shared components
