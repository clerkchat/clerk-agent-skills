#!/bin/bash
# SessionStart and Stop hook for Claude Code cloud sessions only. SessionStart
# records HEAD; Stop diffs the code against that commit, so changes committed
# during the session still count, and blocks the stop once to ask for a real
# run.

[ "$CLAUDE_CODE_REMOTE" = "true" ] || exit 0

# A repository that still ships its own copy keeps it; running both would block
# the stop twice.
[ -x "${CLAUDE_PROJECT_DIR:-.}/.claude/hooks/require-verification.sh" ] && exit 0

input=$(cat)

json_field() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$input" | jq -r "$2"
  else
    printf '%s' "$input" | node -e '
      let s = ""; process.stdin.on("data", d => (s += d)).on("end", () => {
        const v = JSON.parse(s || "{}")[process.argv[1]];
        process.stdout.write(v === undefined || v === null ? "" : String(v));
      });' "$1"
  fi
}

event=$(json_field hook_event_name '.hook_event_name // empty')
session=$(json_field session_id '.session_id // "unknown"')
active=$(json_field stop_hook_active '.stop_hook_active // false')
cwd=$(json_field cwd '.cwd // empty')
[ -n "$session" ] || session=unknown
[ -n "$active" ] || active=false
[ -n "$cwd" ] && cd "$cwd" 2>/dev/null

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0

state_dir="${TMPDIR:-/tmp}/claude-verify"
mkdir -p "$state_dir"
state="$state_dir/$session"
base_file="$state.base"

# Resume and compact also fire SessionStart with the same session id: keep the
# first commit seen so a commit made earlier in the session is not absorbed.
if [ "$event" = "SessionStart" ]; then
  [ -s "$base_file" ] || git rev-parse HEAD > "$base_file" 2>/dev/null
  exit 0
fi

base=$(cat "$base_file" 2>/dev/null)
git cat-file -e "${base:-none}^{commit}" 2>/dev/null || base=HEAD

# Fingerprint changes since the session's base commit, committed or not, plus
# untracked files, ignoring docs-only edits.
hash=$(
  {
    git diff "$base" -- . ':(exclude)*.md' 2>/dev/null
    git ls-files --others --exclude-standard -- . ':(exclude)*.md' 2>/dev/null |
      while IFS= read -r f; do [ -f "$f" ] && shasum "$f"; done
  } | shasum | cut -d' ' -f1
)
empty=$(printf '' | shasum | cut -d' ' -f1)

# Already continuing because of this hook: record the post-verification diff
# (it may include fixes) and let Claude stop.
if [ "$active" = "true" ]; then
  echo "$hash" > "$state"
  exit 0
fi

[ "$hash" = "$empty" ] && exit 0
[ -f "$state" ] && [ "$(cat "$state")" = "$hash" ] && exit 0
echo "$hash" > "$state"

cat >&2 <<'EOF'
Code changed since the last verification. Before finishing, prove the change works by running it, not by re-reading it. If the repository has a run-and-observe skill (.claude/skills/run-*/SKILL.md), follow it; otherwise use its AGENTS.md or CLAUDE.md for how to run things. Run the tests that cover it, exercise the real entry point (route, job, script), and check side effects (DB rows, logs) where relevant. Try one failure or edge case too. Fix anything that fails and re-run. End with a short Verification section listing each command you ran and the key lines of its actual output, plus anything you could not verify and why. If this turn made no code changes of its own, or the change has no runtime behavior, say so in one line and stop.
EOF
exit 2
