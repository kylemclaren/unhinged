#!/bin/bash
# Generate one brand sheet with chatgpt-imagegen (Codex backend).
# usage: run.sh NAME SIZE [REF ...]   -> writes NAME.png beside this script
set -u
cd "$(dirname "$0")"
name="$1"; size="$2"; shift 2
refs=()
for r in "$@"; do refs+=(-i "$r"); done
prompt="$(cat prompts/_style.txt)

$(cat "prompts/$name.txt")"
start=$(date +%s)
"$HOME/Dev/chatgpt-imagegen/chatgpt-imagegen" "$prompt" --backend codex --no-style --model "${IMAGEGEN_MODEL:-gpt-6-astra}" \
  --size "$size" -o "$name.png" --no-progress "${refs[@]}" 2>&1 | tail -4
echo "$name: $(( $(date +%s) - start )) s"
