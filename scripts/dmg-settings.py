from pathlib import Path

app = Path(defines["app"])
files = [str(app)]
symlinks = {"Applications": "/Applications"}
format = "UDZO"
icon = str(app / "Contents/Resources/AppIcon.icns")
background = defines["background"]

# Finder 按点定位图标，坐标与安装背景的 viewBox 对齐。
window_rect = ((180, 160), (460, 210))
icon_size = 72
text_size = 13
icon_locations = {app.name: (112, 83), "Applications": (348, 83)}
