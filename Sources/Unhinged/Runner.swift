/// The script Unhinged installs on the Sprite at ~/.unhinged/runner.sh.
///
/// It snapshots the work as it arrived on a `unhinged/<id>` branch, holds a keep-awake lease
/// (detached processes do not keep a Sprite awake on their own), resumes the Claude
/// conversation headless, and commits what Claude did. State lives in ~/.unhinged/h/<id>/
/// so the Mac can read it without keeping a connection open.
enum Runner {
    static let version = "1"

    static let script = #"""
#!/bin/bash
# Unhinged runner v1: continue a Claude Code session on this Sprite.
# usage: runner.sh ID ROOT CWD SESSION_ID PERMISSION_MODE
ID="$1"; ROOT="$2"; CWD="$3"; SID="$4"; MODE="${5:-bypassPermissions}"; FROM="${6:-cli}"
D="$HOME/.unhinged/h/$ID"
mkdir -p "$D"
echo $$ > "$D/pid"
date +%s > "$D/started"
echo starting > "$D/state"

# Non-interactive SSH shells may miss user-local installs of Claude Code.
export PATH="$HOME/.local/bin:$HOME/.npm-global/bin:/usr/local/bin:$PATH"

# The GitHub token from the Mac: into this process's environment, off the disk.
if [ -f "$D/secrets" ]; then
  GH_TOKEN="$(cat "$D/secrets")"
  rm -f "$D/secrets"
  if [ -n "$GH_TOKEN" ]; then export GH_TOKEN; export GITHUB_TOKEN="$GH_TOKEN"; else unset GH_TOKEN; fi
fi

KA=""
if command -v sprite-env >/dev/null 2>&1; then
  stay_awake() {
    while true; do
      sprite-env keep-awake --for 15m >/dev/null 2>&1
      sleep 240
    done
  }
  stay_awake &
  KA=$!
fi

finish() {
  if [ -n "$KA" ]; then
    kill "$KA" 2>/dev/null
    sprite-env keep-awake --release >/dev/null 2>&1
  fi
}

if ! command -v claude >/dev/null 2>&1; then
  echo "claude is not installed in the sandbox" > "$D/error"
  echo failed > "$D/state"
  finish
  exit 127
fi

G() { git -c user.name=Unhinged -c user.email=unhinged@localhost -c commit.gpgsign=false "$@"; }

cd "$ROOT" || { echo "project folder missing in the sandbox" > "$D/error"; echo failed > "$D/state"; finish; exit 1; }
G checkout -q -B "unhinged/$ID" || { echo "git checkout failed" > "$D/error"; echo failed > "$D/state"; finish; exit 1; }
G add -A
G commit -q --allow-empty --no-verify -m "Unhinged: the work as it left the Mac"
G rev-parse HEAD > "$D/base"

PROMPT="Your Claude Code session just moved from the user's Mac to a cloud sandbox, because they closed their laptop. Carry on with the task you were working on, from exactly where you left off. The user is away, so do not stop to ask questions: make sensible choices and say what you chose. Unhinged has put this copy on branch unhinged/$ID, with one snapshot commit of the work as it left the Mac; that is expected and the user's own branches are untouched, so do not mention it or change git history unless the task asks. When the task is done, finish with a short summary of what you did while they were away."

# A session from the Claude desktop app had tools that don't exist here.
if [ "$FROM" = desktop ]; then
  PROMPT="$PROMPT This session came from the Claude desktop app. Its app-only tools are not available here: the browser pane and previews, computer use, connectors, artifacts, other sessions and anything else named mcp__… that fails. Work with files, the shell and git, and note anything you had to leave for the user."
fi

cd "$CWD" || cd "$ROOT"
echo running > "$D/state"
claude --resume "$SID" -p "$PROMPT" --permission-mode "$MODE" \
  --output-format stream-json --verbose > "$D/claude.jsonl" 2> "$D/claude.err" < /dev/null &
CPID=$!
echo "$CPID" > "$D/claude.pid"

# The Mac asks us to stop by sending TERM to this script.
trap 'echo stopping > "$D/state"; kill -TERM "$CPID" 2>/dev/null' TERM INT

RC=0
while true; do
  wait "$CPID"; RC=$?
  kill -0 "$CPID" 2>/dev/null || break
done

cd "$ROOT"
G add -A
G commit -q --no-verify -m "Unhinged: Claude's work while the lid was shut" || true
G rev-parse HEAD > "$D/result"
echo "$RC" > "$D/exit"
date +%s > "$D/ended"
echo done > "$D/state"
finish
"""#
}
