<p align="center">
  <img src="Docs/icon.png" width="104" alt="">
</p>

<h1 align="center">Fox PiP Tray</h1>
<p align="center">
  Arrange, resize and control Firefox and Waterfox videos together on your Mac.
</p>
<p align="center">
  <a href="https://github.com/vladvisinescu/fox-pip-tray/releases/latest"><strong>Download for Mac</strong></a>
  · <a href="#install">Homebrew</a>
  · <a href="#first-launch">Setup</a>
  · <a href="#party-mode">Party Mode</a>
</p>

![Three live Picture-in-Picture videos from Firefox and Waterfox above one floating toolbar](Docs/tray.png)

Pop out a video in either browser. A floating toolbar appears beneath it. Open a second player and it joins the same row. Drag them together, shrink the group or pause everything in one click.

**Requires macOS 14 Sonoma or later, Apple silicon and Firefox or Waterfox.** No browser extension, account or developer tools required.

## Install

Choose one method. Both use the same disk image.

### Download

1. Open the [latest release](https://github.com/vladvisinescu/fox-pip-tray/releases/latest) and download the arm64 DMG.
2. Open the DMG and drag **Fox PiP Tray** into **Applications**.
3. Eject the disk image and open the app from Applications.

### Homebrew

```sh
brew install --cask vladvisinescu/tap/fox-pip-tray
```

This uses the maintainer’s [Homebrew tap](https://github.com/vladvisinescu/homebrew-tap). Review any trust prompts, then launch **Fox PiP Tray** from Applications.

## First launch

**Apple has not notarized this app.** It uses an ad hoc signature. macOS may block the first launch after either installation method. If you trust the download, follow [Apple’s instructions for opening an unnotarized app](https://support.apple.com/en-us/102445). After attempting to open it, look for **Open Anyway** under **System Settings → Privacy & Security**. Leave system security protections enabled.

1. Open the setup guide. It appears automatically on first launch.
2. Enable **Fox PiP Tray** under **Privacy & Security → Accessibility**. This lets the app position the players and use their playback controls.
3. Play a video in Firefox or Waterfox. Click the browser’s Picture-in-Picture button or choose the Picture-in-Picture option in the video’s context menu.

The app lives in the menu bar. Click its PiP icon to reopen **Setup Guide**, change **Settings** or quit. The toolbar hides when you close the last player.

<details>
<summary>See the setup window</summary>

![The welcome window after Accessibility has been granted](Docs/setup.png)

</details>

## Controls

| Control | What it does |
| --- | --- |
| Drag grip | Move the group, including between displays. |
| Horizontal arrows | Drag left to enlarge the videos or right to shrink them. |
| Compact / Restore | Shrink the group around its lower-right corner, then return to the previous size. |
| Pause All / Play All | Pause playing videos. When all available players are paused, resume them. |
| Mute All / Unmute All | Silence the remaining audible players or restore audio when all are muted. |
| Minimize / Show Videos | Hide the previews while keeping the toolbar and playback active. A thin edge may remain visible. |
| Settings | Choose spacing and the number of videos per row for each display width. |

## Party Mode

Click **Party Mode** to fill the tray’s display with a moving collage of your live PiP videos. Press **Esc** to return. You can close one browser and keep watching videos from the other.

![Party Mode showing a moving wall of six colored test clips](Docs/party.gif)

**Privacy.** Only Party Mode requests Screen Recording, listed on some systems as **Screen & System Audio Recording**. The app captures the tracked player windows locally. It does not record audio, save the video or upload it. Decline this permission to keep using the regular toolbar without Party Mode.

## Compatibility and troubleshooting

- **No toolbar?** Check that a video is in the browser’s native Picture-in-Picture mode. Check Accessibility for the installed copy, then quit and reopen Fox PiP Tray.
- **A playback button is unavailable?** The tray skips controls whose state it can’t identify. Try the browser's own controls. Browser updates can change which labels are exposed.
- **Languages.** The app interface is English. The tray recognizes English, Spanish, French, German, Italian, Portuguese and Romanian browser controls. English Firefox and Spanish Waterfox were tested together on macOS. Other translations were checked against browser resources and automated tests.
- **Party Mode stays blank?** Check Screen Recording for Fox PiP Tray and relaunch the app. Make sure a PiP player is visible and playing.
- **Upgrading from Firefox PiP Tray?** Quit the old app first. The new name keeps your column and spacing preferences. Check permissions again if macOS asks.

[Report a problem](https://github.com/vladvisinescu/fox-pip-tray/issues) with your macOS version, browser version, interface language and steps to reproduce it. Please remove private content from screenshots.

## Update or uninstall

For a direct download, quit the app and replace it with the latest release in Applications. To remove it, quit and move it to the Trash. For Homebrew, quit the app and run the relevant command.

```sh
brew upgrade --cask vladvisinescu/tap/fox-pip-tray
brew uninstall --cask vladvisinescu/tap/fox-pip-tray
```

## Development

On an Apple silicon Mac with the Xcode Command Line Tools installed, run the checks and build from the repository root.

```sh
./tools/test.sh
./tools/build.sh
open ".build/Fox PiP Tray.app"
```

Open [the local playback fixture](Validation/fixture.html) in either browser. Once the six silent clips start, pop them out in order. Clip 06 is portrait. Add `#2` to the file URL to show just clip 02.

For local diagnostics, `./tools/build.sh --validation` includes a log at `.build/native-validation.log` with window geometry and foreground app identifiers. Normal releases omit this log.

[Release guide](Docs/RELEASING.md) · [MIT license](LICENSE)

Fox PiP Tray is an independent utility and is not affiliated with Mozilla or Waterfox.
