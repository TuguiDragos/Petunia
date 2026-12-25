# What dmgbuild needs to make the disk image. release.sh gives every value with -D.
import os.path

app = defines["app"]
x, there, y = int(defines["x"]), int(defines["there"]), int(defines["y"])

format = "ULFO"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents", "Resources", "Petunia.icns")
background = defines["background"]
window_rect = ((240, 240), (int(defines["width"]), int(defines["height"])))
default_view = "icon-view"
show_icon_preview = False
icon_size = 128
text_size = 13
icon_locations = {"Petunia.app": (x, y), "Applications": (there, y)}
