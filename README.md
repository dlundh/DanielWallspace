# DanielWallspace

Live wallpapers for macOS 14 and later. No ads, accounts, purchases, tracking or network access.

![The DanielWallspace library window with its built-in animated scenes](docs/screenshot.png)

- Ten original animated scenes drawn with Metal
- Your own videos as wallpapers (add or drag in; muted and looped)
- Your own title and description for any wallpaper
- A different wallpaper on each display
- Menu bar panel with previous/pause/next, speed, recent wallpapers and live CPU and memory use
- In the Dock while its window is open, menu bar only when you close it
- Playlists, and auto-change with shuffle and light/dark mode tags
- Search by title, description or related meaning, entirely on your Mac
- Optional frames around the wallpaper
- Pauses when covered, asleep, on battery, in Low Power Mode, or when the Mac runs hot or its processor stays busy
- Optional matching still for the desktop picture and lock screen

Build and install: `./build.sh --install`

## Live lock screen (macOS 26 and later, experimental)

The app includes a wallpaper extension, so macOS can draw the scenes and your own videos itself: System Settings > Wallpaper > DanielWallspace.
The app shares its library with the extension through an app group, so this needs a signed build.

This uses Apple's private WallpaperExtensionKit through the hand-written declarations in `Extension/Interfaces`.
Apple can change or block it in any update, and it is not suitable for the App Store. The extension point also declares a
private entitlement that this app does not have; macOS 27.2 loads the extension without it.
If the extension fails to build, `build.sh` leaves it out and the rest of the app works as before.
Only import videos you have the right to use. This is an independent project with its own code and artwork.
It is not affiliated with or endorsed by Wallspace or Apple.
