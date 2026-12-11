#!/bin/zsh
# Regenerates AppIcon.appiconset from AppIcon.svg (AppKit native SVG rendering, no external deps).
set -e
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
DESIGN="$(dirname "$SCRIPTS")"
SCRATCH="${TMPDIR:-/tmp}/bcp-icon"
mkdir -p "$SCRATCH"
OUT=$DESIGN/AppIcon.appiconset
[ -x $SCRATCH/render_icon ] || swiftc -O $SCRIPTS/render_icon.swift -o $SCRATCH/render_icon
mkdir -p $OUT
for s in 16 32 128 256 512; do
  $SCRATCH/render_icon $DESIGN/AppIcon.svg $OUT/icon_${s}x${s}.png $s
  $SCRATCH/render_icon $DESIGN/AppIcon.svg $OUT/icon_${s}x${s}@2x.png $((s*2))
done
$SCRATCH/render_icon $DESIGN/AppIcon.svg $DESIGN/AppIcon-preview-512.png 512
cat > $OUT/Contents.json <<'JSON'
{
  "images" : [
    { "filename" : "icon_16x16.png",      "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_16x16@2x.png",   "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32x32.png",      "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_32x32@2x.png",   "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128x128.png",    "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_128x128@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256x256.png",    "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_256x256@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512x512.png",    "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_512x512@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
