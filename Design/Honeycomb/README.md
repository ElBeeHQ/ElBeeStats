# ElBee Stats: Honeycomb Chart icon

The app icon from 1.3.1: an ink hexagon (a honeycomb cell, for the "Bee" in ElBee) around an amber cell with a white rising line. It replaces the Stats Monitor (`../StatsMonitor/`), whose screen-on-a-stand outline was too close to ElBee Player's Antenna TV. It keeps ElBee Player's colours and construction, so the two still look like a family.

## Files
- `ElBeeStatsHoneycomb-master.svg` and `-1024.png`: full-detail source and 1024px master with transparent corners. The squircle is 824px with a 100px margin, following Apple's macOS template, and includes the soft base shadow. Used for 64px and up.
- `ElBeeStatsHoneycomb-small.svg`: simplified source for 32px and 16px.
- `AppIcon.appiconset/`: the asset catalog set (10 PNGs plus `Contents.json`, idiom `mac`), copied to `GitHubDownloadStats/Assets.xcassets/AppIcon.appiconset`.
- `ElBeeStatsHoneycomb-badge.svg` plus `-badge-1024.png`, `-badge-256.png` and `-badge-64.png`: the mark without the tile, on a transparent background. The 256px badge is the app's `BrandBadge`.
- `ElBeeStatsHoneycomb-menubar.svg`: the menu bar icon, an 18 × 18 pt one-colour outline of the hexagon and the rising line, used as the `MenuBarIcon` template image.
- `render.swift`: renders an SVG to a transparent PNG with WebKit.

## Colours
The same as ElBee Player and the Stats Monitor.
- Squircle: cream `#FFFAF0` to `#F1E3C8`, with a hairline rim of `#7A5200` at 12%.
- Outer hexagon: ink `#363C56` to `#1D2133`, corners rounded.
- Inner hexagon: `#FFD670` to `#FFB020` to `#F09400`, with a soft amber glow and a white top sheen.
- Rising line: white.

## Small sizes (32px and 16px)
- Removes: the glow, the sheen and the drop shadows.
- Enlarges: the outer hexagon, flat `#262A3E`, with a flat `#FFB020` inner cell.
- Thickens: the rising line (32 units instead of 20).
- Changes: the squircle is flat `#FAF0DD` with a stronger rim (28%).

## Regenerating the PNGs
```bash
swiftc -O render.swift -o /tmp/svgrender
/tmp/svgrender ElBeeStatsHoneycomb-master.svg ElBeeStatsHoneycomb-1024.png 1024
sips -Z 1024 ElBeeStatsHoneycomb-1024.png
```
WebKit renders at the screen's scale (2048px on a Retina display), hence the `sips` step. Scale the 1024px master down for 64px and up, and the small master for 16px and 32px.
