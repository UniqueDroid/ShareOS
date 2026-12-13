#!/bin/sh
# Copies the logos from branding/ into the web interface and the website and
# renders the PNG icons from the SVG app icon and favicon. Run it again after
# changing anything in branding/ and commit the results.
#
#   tools/branding-export.sh
#
# Needs rsvg-convert (librsvg) and ImageMagick (convert).
set -eu

cd "$(dirname "$0")/.."
B=branding
W=src/shareos-core/www
S=website/assets
for t in rsvg-convert convert; do
	command -v $t >/dev/null || { echo "$t is missing" >&2; exit 1; }
done
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# web interface: horizontal logo in the header, stacked on the login pages
cp $B/logos/shareos-logo-horizontal-light.svg $W/logo-light.svg
cp $B/logos/shareos-logo-horizontal-dark.svg $W/logo-dark.svg
cp $B/logos/shareos-logo-stacked-light.svg $W/logo-stacked-light.svg
cp $B/logos/shareos-logo-stacked-dark.svg $W/logo-stacked-dark.svg

# website: stacked logo in the hero, horizontal in the navigation
cp $B/logos/shareos-logo-stacked-light.svg $S/logo-light.svg
cp $B/logos/shareos-logo-stacked-dark.svg $S/logo-dark.svg
cp $B/logos/shareos-logo-horizontal-light.svg $S/logo-horizontal-light.svg
cp $B/logos/shareos-logo-horizontal-dark.svg $S/logo-horizontal-dark.svg

# icons: the favicon is the simplified mark (the web interface tints it in the
# accent colour); the apple-touch icon is square (iOS rounds it itself); the
# maskable icon keeps the mark inside the safe zone (80 %) on a full tile
rsvg-convert -w 64 $B/app-icons/shareos-favicon.svg -o $T/favicon.png
rsvg-convert -w 192 $B/app-icons/shareos-app-icon.svg -o $T/icon-192.png
rsvg-convert -w 512 $B/app-icons/shareos-app-icon.svg -o $T/icon-512.png
rsvg-convert -w 180 -b '#1b2433' $B/app-icons/shareos-app-icon.svg -o $T/apple-touch-icon.png
rsvg-convert -w 410 $B/app-icons/shareos-app-icon.svg -o $T/inner.png
convert -size 512x512 xc:'#1b2433' $T/inner.png -gravity center -composite -depth 8 -strip PNG24:$T/icon-maskable-512.png

for f in favicon icon-192 icon-512 apple-touch-icon icon-maskable-512; do
	cp $T/$f.png $W/$f.png
done
for f in favicon icon-192 icon-512; do
	cp $T/$f.png $S/$f.png
done
echo "branding exported"
