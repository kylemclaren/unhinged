#!/bin/bash
# Round 6: laptop posed like the menu bar glyph (lid upright, hinge left).  usage: run.sh NAME
set -u
cd "$(dirname "$0")"
name="$1"
prompt="$(cat prompts/_brief.txt)

$(cat "prompts/$name.txt")"
start=$(date +%s)
"$HOME/Dev/chatgpt-imagegen/chatgpt-imagegen" "$prompt" --backend codex --no-style \
  --model "${IMAGEGEN_MODEL:-gpt-6-astra}" --size 1024x1024 -i ref-upright.png -i "../r5/$name-solo.png" -o "$name.png" --no-progress 2>&1 | tail -3
echo "$name: $(( $(date +%s) - start )) s"
