import os

app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon = "Icon/AppIcon.icns"
format = "UDZO"
background = defines["background"]
window_rect = ((150, 150), (660, 420))
icon_locations = {os.path.basename(app): (164, 196), "Applications": (496, 196)}
icon_size = 112
text_size = 13
