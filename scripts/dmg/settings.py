# dmgbuild settings for Unibrow.dmg (scripts/make-dmg.sh): a small fixed window,
# the app on the left, the Applications folder on the right, an arrow between
# them. dmgbuild writes the window's layout (.DS_Store) itself; Finder is never
# scripted, so this runs on a build machine with nobody logged in.
#
#   dmgbuild -s scripts/dmg/settings.py -D app=<Unibrow.app> Unibrow <out.dmg>
import os

app = defines["app"]  # noqa: F821  (dmgbuild provides `defines`)
here = defines["here"]  # noqa: F821

format = "UDZO"  # compressed, read-only
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}

# The background has a 2x version inside (background.svg is its source).
background = os.path.join(here, "background.tiff")
window_rect = ((200, 160), (560, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

arrange_by = None
icon_size = 112
text_size = 13
label_pos = "bottom"
icon_locations = {
    os.path.basename(app): (150, 150),
    "Applications": (410, 150),
}
