#!/bin/bash
# Round 2: one concept board per prompt, no reference images.
# usage: run.sh NAME   -> writes NAME.png beside this script
set -u
cd "$(dirname "$0")"
name="$1"
prompt="$(cat prompts/_brief.txt)

$(cat "prompts/$name.txt")"
start=$(date +%s)
"$HOME/Dev/chatgpt-imagegen/chatgpt-imagegen" "$prompt" --backend codex --no-style \
  --model "${IMAGEGEN_MODEL:-gpt-6-astra}" --size 1536x1024 -o "$name.png" --no-progress 2>&1 | tail -3
echo "$name: $(( $(date +%s) - start )) s"
