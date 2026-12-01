# dmgbuild settings: the app on the left, Applications on the right, an arrow between them.
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
background = "dmg/background.png"   # background@2x.png next to it is used on Retina screens
format = "UDZO"   # make.py converts it
filesystem = "HFS+"
window_rect = ((200, 160), (660, 420))
default_view = "icon-view"
show_toolbar = show_sidebar = show_status_bar = show_tab_view = show_pathbar = False
icon_size = 120
text_size = 14
icon_locations = {"Sit Upright.app": (165, 195), "Applications": (495, 195)}
