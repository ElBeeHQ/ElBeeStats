# ElBee Stats: Stats Monitor icon

The app icon: a screen on a stand showing a rising trend arrow. It uses the same construction as the ElBee Player icon (AntennaTV), so the two apps sit together as a family.

## Files
- `ElBeeStatsMonitor-1024.png`: 1024px master with transparent corners. The squircle is 824px with a 100px margin, following Apple's macOS template, and includes the soft base shadow.
- `ElBeeStatsMonitor-master.svg`: full-detail source, used for 64px and up.
- `ElBeeStatsMonitor-small.svg`: simplified source, used for 32px and 16px.
- `AppIcon.appiconset/`: ready-to-use asset catalog set (10 PNGs plus `Contents.json`, idiom `mac`). It's already copied to `GitHubDownloadStats/Assets.xcassets/AppIcon.appiconset`.
- `ElBeeStatsMonitor-badge.svg` plus `-badge-1024.png`, `-badge-256.png` and `-badge-64.png`: the monitor without the tile, on a transparent background, for an About window or website.

- `ElBeeStatsMonitor-menubar.svg`: the menu bar icon, an 18 × 18 pt one-colour outline of the monitor and trend arrow. macOS tints it to match the menu bar. It's used as the `MenuBarIcon` template image in the asset catalog.

The other concepts that were considered are in `Design/Logo/`.

## Colours
These are the same as ElBee Player.
- Squircle: cream `#FFFAF0` to `#F1E3C8`, with a hairline rim of `#7A5200` at 12%.
- Monitor body: ink `#363C56` to `#1D2133`. Stand: `#262A3E`, with an amber `#FFB020` dot.
- Screen: `#FFD670` to `#FFB020` to `#F09400`, with a soft amber glow and a white top sheen.
- Trend arrow: white.

## Small sizes (32px and 16px)
- Removes: the glow, the screen sheen, the body highlight rim, the drop shadows and the stand's dot.
- Enlarges: the monitor (about 117%), with a flat ink body and a flat `#FFB020` screen.
- Thickens: the trend arrow (30 units instead of 20).
- Changes: the squircle is flat `#FAF0DD` with a stronger rim (28%).

64px uses the full master.

## Regenerating the PNGs
Render each SVG at 1024px with a transparent background, using a WebKit-based renderer so the filters (glow, shadows) come out right. Quick Look's `qlmanage` gives an opaque white background. Then scale the 1024px master down for 64px and up, and the small master for 16px and 32px.
