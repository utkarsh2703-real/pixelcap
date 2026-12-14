# PixelCap icons
Use AppIcon.icns in the app bundle. The existing build regenerates it, so update Scripts/make-icons.sh to use the supplied AppIcon.iconset instead of drawing the old battery. PixelCap.png is the 1024 px master.

For MenuBarIcon.pixels use menu-grids.json as the reference. Each row runs left to right from the top, # filled and . transparent. Preserve the existing 18 pt template rendering and charge thresholds. Use visor for no badge, bolt for charging and lock for holding. The suffix 0 through 4 is the existing bar count. MenuBar contains equivalent transparent 1× and 2× PNGs. Check both appearances in the running app before release.
