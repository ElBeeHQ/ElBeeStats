# dmgbuild settings for the install window: the disk image people download from GitHub. Opening it shows ElBee
# Stats and an Applications shortcut over the picture Scripts/dmg_background.swift draws (same size and positions).
#
# Usage: dmgbuild -s Scripts/dmg_settings.py -D app="path/to/ElBee Stats.app" "ElBee Stats" out.dmg
import os.path

app = defines["app"]  # noqa: F821 (dmgbuild provides `defines`)
app_name = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents", "Resources", "AppIcon.icns")   # the mounted disk's icon on the desktop

background = defines.get("background", "Distribution/dmg/background.png")  # noqa: F821 (run from the repository root)
window_rect = ((200, 160), (660, 448))   # the title bar takes 28 of the height; the picture fills the rest
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 128
text_size = 13
icon_locations = {app_name: (170, 196), "Applications": (490, 196)}
