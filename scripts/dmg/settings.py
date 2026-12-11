# dmgbuild settings for the Hue DMG (used by scripts/make-dmg.sh; https://dmgbuild.readthedocs.io).
#
# dmgbuild writes the Finder window layout (.DS_Store) itself instead of scripting Finder, so the same
# layout comes out on a headless CI runner and on a desktop Mac.
#
# Window frame: 660 x 432 points, the size of Resources/dmg/background.svg (the title bar is part of the frame,
# so the background always covers the content area). Hue.app on the left, an Applications
# link on the right, the arrow and the "drag to Applications" text are drawn in the background.
import os.path

app = defines["app"]  # path to Hue.app
root = defines["root"]  # repository root
app_name = os.path.basename(app)

format = "ULFO"  # LZFSE-compressed, read-only (macOS 10.11+)
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
hide_extensions = [app_name]
icon = os.path.join(root, "Resources/AppIcon.icns")  # volume icon

# background.png has a background@2x.png next to it; dmgbuild combines the two into a Retina TIFF.
background = os.path.join(root, "Resources/dmg/background.png")
window_rect = ((200, 140), (660, 432))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
include_icon_view_settings = True
include_list_view_settings = False
arrange_by = None
icon_size = 128
text_size = 13
icon_locations = {
    app_name: (165, 185),
    "Applications": (495, 185),
}
