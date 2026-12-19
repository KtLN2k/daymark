# Daymark
### iOS - https://ktln2k.github.io/daymark

A calendar wallpaper for your Mac and iPhone that redraws itself every day, with today circled in red pen.

[עברית](README.he.md)

<p>
  <img src="previews/mac.png" width="640" alt="Daymark on a Mac: November 2026, the month grid with the 11th circled, and a huge 11">
  <img src="previews/iphone.png" width="148" alt="Daymark on an iPhone lock screen">
</p>
<p>
  <img src="previews/mac-dark.png" width="640" alt="Daymark in dark mode on a Mac: December 2026 with the 19th circled">
  <img src="previews/iphone-dark.png" width="148" alt="Daymark in dark mode on an iPhone lock screen">
</p>

The month name and its grid sit on one side, and the month's number fills the other side in huge type. Today's date gets a red loop that looks drawn by hand. The loop's shape changes a little every day.

## Install on a Mac

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/KtLN2k/daymark/main/get.sh | bash
```

What the installer does:

- Sets today's wallpaper on every screen, each at its own resolution.
- Saves your current wallpaper, so uninstalling puts it back.
- Redraws the wallpaper at midnight, at login, and every 15 minutes (in case the Mac slept through midnight or you plugged in a screen).
- Saves iPhone lock screens to iCloud Drive (see below).

It needs macOS 12 or later, and works on both Apple silicon and Intel Macs.

### Options

Add options after `bash -s --`:

```bash
curl -fsSL https://raw.githubusercontent.com/KtLN2k/daymark/main/get.sh | bash -s -- --theme dark
```

| Option | What it does |
| --- | --- |
| `--theme dark` | Dark wallpaper |
| `--theme auto` | Follows macOS light or dark mode |
| `--week-start mon` | Weeks start on Monday (default: Sunday) |
| `--no-iphone` | Don't save iPhone lock screens to iCloud Drive |

To change an option later, run the installer again with the new option.

## iPhone lock screen

An app on an iPhone can't change its own wallpaper, but a Shortcut can. You build a small Shortcut that picks today's image, and an automation runs it every night. Where the image comes from depends on whether you have a Mac:

- **With a Mac running Daymark:** the Mac saves a lock screen for each day, six weeks ahead, in iCloud Drive › Daymark (`2026-12-19.png`). Your iPhone needs to use the same Apple ID.
- **Without a Mac:** this repository publishes the images on its website every week, at
  `https://ktln2k.github.io/daymark/iphone/<style>/<date>.png`.
  The style is `light-sun`, `light-mon`, `dark-sun` or `dark-mon` (theme, then the first day of the week).

### Build the Shortcut (once)

1. Make sure your current lock screen is a **Photos** wallpaper. If it isn't: touch and hold the lock screen, tap `+`, choose Photos, and pick any photo.
2. In Shortcuts, create a new shortcut named `Daymark` with three actions:
   1. **Format Date**: Date is *Current Date*, Date Format is *Custom*, Format String is `yyyy-MM-dd`.
   2. Get today's image, using one of these:
      - **With a Mac**: add **Get File**, turn off *Show Document Picker*, set *Folder* to iCloud Drive › `Daymark`, and set *File Path* to the *Formatted Date* variable followed by `.png`.
      - **Without a Mac**: add **Get Contents of URL**, with the URL `https://ktln2k.github.io/daymark/iphone/light-sun/`, then the *Formatted Date* variable, then `.png`.
   3. **Set Wallpaper Photo**: use the image from the previous action, set it on the *Lock Screen*, and expand the action to turn off *Show Preview* and *Crop to Subject*.
3. Run it once and check that your lock screen changed.

### Run it every night

In Shortcuts, open **Automation**, tap `+`, choose **Time of Day**, set `00:01` and *Daily*, choose **Run Immediately**, and pick the `Daymark` shortcut.

## Uninstall

```bash
bash ~/Library/Application\ Support/Daymark/uninstall.sh
```

This puts your previous wallpaper back and removes everything Daymark added, including the iCloud Drive folder. On the iPhone, delete the shortcut and the automation yourself.

## Notes

- If you use several Spaces and only one of them changed, turn on *Show on all Spaces* in System Settings › Wallpaper.
- While Daymark is installed, it puts the calendar back within 15 minutes if you choose another wallpaper. Uninstall it to stop.
- If macOS asks whether Daymark may access iCloud Drive, allow it. Without that, the Mac can't save the iPhone images.
- The log is at `~/Library/Application Support/Daymark/daymark.log`.

## Build from source

Building needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh           # builds bin/Daymark.app (Apple silicon + Intel)
bash install.sh      # installs the app you just built; takes the same options
```

To draw a wallpaper for any date without changing yours:

```bash
bin/Daymark.app/Contents/MacOS/daymark render --date 2026-11-11 --out mac.png
bin/Daymark.app/Contents/MacOS/daymark render --device iphone --date 2026-11-11 --out iphone.png
bin/Daymark.app/Contents/MacOS/daymark render --size 2560x1440 --scale 1 --out monitor.png
```

| File | What it does |
| --- | --- |
| `Sources/main.swift` | Draws the wallpapers and applies them (Swift, no dependencies) |
| `build.sh` | Builds `bin/Daymark.app` |
| `install.sh`, `uninstall.sh` | Install and remove, including the LaunchAgent `local.daymark.wallpaper` |
| `get.sh` | The one-line installer: downloads the latest release and runs `install.sh` |
| `scripts/render-site.sh`, `site-index.html` | The website with the iPhone images |
| `.github/workflows/release.yml` | Pushing a tag like `v1.0.0` builds `Daymark.zip` and attaches it to a release |
| `.github/workflows/pages.yml` | Renders the iPhone images for the next ten weeks and publishes the site, every Monday |

Daymark runs as a hidden app (no Dock icon), because recent macOS versions ignore wallpaper changes requested by a plain command-line tool. If you change the drawing, bump `designVersion` in `main.swift`, so installed Macs redraw their wallpaper.

## License

[MIT](LICENSE)
