#!/bin/bash
# Puts the picture and the sound together.
#   mix.sh VIDEO OUT [MUSIC]
# VIDEO is a silent .mp4 of the take. With MUSIC (any audio file), the bed is trimmed to the
# picture, ducked a little under the effects and faded out at the end.
# Loudness: about -16 LUFS integrated, true peak -1.5 dB, which suits X and phone speakers.
set -euo pipefail
cd "$(dirname "$0")"
video="$1"; out="$2"; music="${3:-}"
len=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$video")
fx='[1:a]acompressor=threshold=-34dB:ratio=5:attack=2:release=90:makeup=10dB,alimiter=limit=0.9[fx]'
if [ -n "$music" ]; then
  fade=$(python3 -c "print(max(0, $len - 1.6))")
  ffmpeg -y -loglevel error -i "$video" -i sfx.wav -i "$music" -filter_complex \
    "$fx;[fx]asplit[fxa][fxkey];[2:a]atrim=0:$len,asetpts=N/SR/TB,afade=t=in:d=0.4,afade=t=out:st=$fade:d=1.6,volume=-9dB[bed];\
[bed][fxkey]sidechaincompress=threshold=0.05:ratio=3:attack=5:release=200[ducked];\
[ducked][fxa]amix=inputs=2:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=11[a]" \
    -map 0:v -map "[a]" -c:v copy -c:a aac -b:a 192k -shortest -movflags +faststart "$out"
else
  ffmpeg -y -loglevel error -i "$video" -i sfx.wav -filter_complex "$fx;[fx]loudnorm=I=-18:TP=-1.5[a]" \
    -map 0:v -map "[a]" -c:v copy -c:a aac -b:a 192k -shortest -movflags +faststart "$out"
fi
echo "wrote $out"
