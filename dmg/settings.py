# Einstellungen für dmgbuild: links die App, ein Pfeil, rechts „Programme“, darunter ein Hinweis zum ersten Start.
#   dmgbuild -s dmg/settings.py -D app=<Ordner>/Nische.app Nische <Ordner>/Nische.dmg
# Die Anordnung passt zu hintergrund.tiff (640 x 400 Punkte, Symbole mittig bei x 170 / 470, y 160), gezeichnet
# von dmg/hintergrund.swift. Der Finder zeichnet Fenster mit Hintergrundbild immer hell, darum ist es weiß.
# Aufbau wie bei BarDrop (github.com/zzuuuiii/BarDrop, dmg/settings.py).
import os

app = defines["app"]  # noqa: F821 (setzt dmgbuild)
here = defines.get("dir", "dmg")  # noqa: F821
name = os.path.basename(app)

files = [app]
symlinks = {"Applications": "/Applications"}
format = defines.get("format", "UDZO")  # noqa: F821
filesystem = defines.get("filesystem", "HFS+")  # noqa: F821
size = None

# Symbol des Laufwerks = Symbol der App
icon = os.path.join(app, "Contents", "Resources", "AppIcon.icns")

background = os.path.join(here, "hintergrund.tiff")
window_rect = ((200, 160), (640, 428))  # äußerer Rahmen, mit 28 Punkten Titelleiste
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
show_pathbar = False
show_sidebar = False
show_tab_view = False
show_icon_preview = False
include_icon_view_settings = True
arrange_by = None
icon_size = 112
text_size = 13
icon_locations = {name: (170, 160), "Applications": (470, 160)}
