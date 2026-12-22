#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for i in Search Browse Pick Ideas Draft Carousel Drive Manual; do magick Source/UI/$i.png -crop 2160x1444+0+106 +repage -background '#1e1e1e' -alpha remove -alpha off Source/$i.png; done
ffmpeg -loglevel error -ss 0.5 -i Source/Pacific-reel.mp4 -frames:v 1 -y Source/Poster.png
# AVPlayer is a separate hardware surface. Insert the exact exported video frame at its native position.
magick Source/UI/Export.png \( Source/Poster.png -resize '476x844^' -gravity center -extent 476x844 \) -gravity northwest -geometry +48+166 -compose Over -composite -background '#1e1e1e' -alpha remove -alpha off Source/Export.png
