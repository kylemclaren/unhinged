#!/bin/bash
# Traces black-on-white engraving art into vector paths, and records its bounding box.
# usage: trace.sh NAME   (reads ../../gen/r4/NAME.png, writes NAME.svg here)
#
# Needs ImageMagick (magick) and potrace. potrace is not installed on this Mac;
# the first trace was run on a Sprite. Options used: fine  -t 10 -a 1.1 -O 0.5
#                                                    bold  -t 14 -a 1.2 -O 0.6
set -euo pipefail
cd "$(dirname "$0")"
name="$1"; shift
opts=("${@:--t 10 -a 1.1 -O 0.5}")
# Upscale 3x before thresholding so potrace has smooth edges to follow.
magick "../../gen/r4/$name.png" -colorspace Gray -filter Lanczos -resize 300% -threshold 52% -type bilevel "$name.pbm"
magick "$name.pbm" -format '%@ %w\n' info:   # bounding box: put these numbers in bbox.json
potrace -s -u 1 ${opts[@]} "$name.pbm" -o "$name.svg"
rm -f "$name.pbm"
