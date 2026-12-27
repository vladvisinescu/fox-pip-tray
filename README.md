# Firefox PiP Tray

A native macOS 14+ helper that arranges Firefox’s own Picture-in-Picture windows with an AppKit floating control bar. It uses Accessibility to move the video windows and a SwiftUI Settings window to configure the layout.

## Run

```sh
./tools/build.sh
open ".build/Firefox PiP Tray.app"
```

On first launch, enable **Firefox PiP Tray** in **System Settings → Privacy & Security → Accessibility**. Open a video with Firefox’s own PiP button or its video context menu. The bar appears below the players.

- Drag the grip to move the group. Drag the horizontal arrows left to enlarge it, or right to shrink it.
- **Compact** reduces the group around the bottom-right corner. **Restore** returns to the previous size.
- **Mute All** and **Pause All** use Firefox’s own PiP controls. They switch to **Unmute All** or **Play All** when every available player is muted or paused.
- **Minimize** keeps the toolbar visible while moving the previews to the display edge. macOS can leave a one-point strip at the edge. **Show Videos** brings the same players back without changing playback.
- **Party Mode** fills the tray’s display with shuffled copies of the live PiP videos. Each column scrolls slowly up or down and loops at the screen edge. Videos keep their original aspect ratios. Press **Esc** to return to the tray previews. On first use, allow **Firefox PiP Tray** under **Privacy & Security → Screen & System Audio Recording**. The app mirrors the PiP video locally and Firefox handles audio.
- Open **Settings** from the gear or menu bar. Videos per row follow the usable width of the display that holds the tray. Gaps are measured in points at the normal size.
- Firefox shows its own playback controls on hover. In Firefox 160, the timeline requires a player taller than 200 CSS px and wider than 300 CSS px. The skip buttons require a width above 300 CSS px. Firefox must also be able to seek the source.

The prototype identifies the English Firefox PiP title together with the window server’s floating layer. Firefox owns the video window corners and exposes no radius setting through Accessibility.

## Validate

Open [the local playback fixture](Validation/fixture.html) in Firefox. After the six clips initialize, use Firefox’s **Watch in Picture-in-Picture** video menu to pop them out in order. Clip 06 is portrait. A fragment such as `#2` loads just one clip.

`./tools/build.sh --validation` writes local frame and focus checks to `.build/native-validation.log`. The layout checks can be run after building the helper.

```sh
swiftc -module-cache-path .build/ModuleCache Sources/PiPTray/TrayLayout.swift Validation/LayoutChecks.swift -o .build/layout-checks
.build/layout-checks
```

Native captures are available for [two players](Validation/two-firefox-pip.png) and [six players across two rows](Validation/six-firefox-pip-two-rows.png).
