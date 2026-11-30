#!/bin/bash
# Laptop only, no arrow or dashed positions: those are drawn in SVG.  usage: run-solo.sh NAME
set -u
cd "$(dirname "$0")"
name="$1"
prompt="$(cat prompts/_brief-solo.txt)

$(cat "prompts/$name.txt" | sed 's/; delicate dashed lines for the earlier lid positions//; s/; a heavy arrow with a large head; the dashed earlier lid positions drawn with thick dashes//')"
start=$(date +%s)
"$HOME/Dev/chatgpt-imagegen/chatgpt-imagegen" "$prompt" --backend codex --no-style \
  --model "${IMAGEGEN_MODEL:-gpt-6-astra}" --size 1024x1024 -i ref-profile.png -i "$name.png" -o "$name-solo.png" --no-progress 2>&1 | tail -3
echo "$name-solo: $(( $(date +%s) - start )) s"
