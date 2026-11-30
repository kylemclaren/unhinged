#!/bin/bash
# Round 3: Fig. 1 development, using the approved board as the style reference.
# usage: run.sh NAME SIZE
set -u
cd "$(dirname "$0")"
name="$1"; size="$2"
prompt="$(cat prompts/_brief.txt)

$(cat "prompts/$name.txt")"
start=$(date +%s)
"$HOME/Dev/chatgpt-imagegen/chatgpt-imagegen" "$prompt" --backend codex --no-style \
  --model "${IMAGEGEN_MODEL:-gpt-6-astra}" --size "$size" -i ../r2/patent.png -o "$name.png" --no-progress 2>&1 | tail -3
echo "$name: $(( $(date +%s) - start )) s"
