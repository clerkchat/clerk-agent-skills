#!/bin/bash
# PostToolUse (Bash) and Stop hook for Claude Code cloud sessions only.
# PostToolUse marks the session when a git commit succeeds, in any repository.
# Stop blocks once to ask for a real run when a commit was marked, or when the
# uncommitted code across the session's repositories differs from what was last
# verified.

[ "$CLAUDE_CODE_REMOTE" = "true" ] || exit 0

# A repository that still ships its own copy keeps it; running both would block
# the stop twice.
[ -x "${CLAUDE_PROJECT_DIR:-.}/.claude/hooks/require-verification.sh" ] && exit 0

input=$(cat)

# field <dotted.path>: prints the value at that path of the hook input, or
# nothing.
field() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$input" | jq -r ".$1 // empty"
  else
    printf '%s' "$input" | node -e '
      let s = ""; process.stdin.on("data", d => (s += d)).on("end", () => {
        let v = JSON.parse(s || "{}");
        for (const k of process.argv[1].split(".")) v = v == null ? v : v[k];
        process.stdout.write(v === undefined || v === null ? "" : String(v));
      });' "$1"
  fi
}

event=$(field hook_event_name)
session=$(field session_id)
[ -n "$session" ] || session=unknown

state_dir="${TMPDIR:-/tmp}/claude-verify"
mkdir -p "$state_dir"
state="$state_dir/$session"
committed="$state.committed"

# A commit takes its changes out of `git diff HEAD`, so remember that one
# happened. PostToolUse only fires when the command succeeded.
if [ "$event" = "PostToolUse" ]; then
  field tool_input.command |
    grep -E '(^|[^[:alnum:]_.-])git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)*[[:space:]]+commit([[:space:]]|$)' >/dev/null &&
    touch "$committed"
  exit 0
fi

cwd=$(field cwd)
root=${CLAUDE_PROJECT_DIR:-$cwd}

# Every repository the session can have touched: the one containing the
# session's top-level folder, every checkout up to two levels below it (a cloud
# session starts in /home/user with the repositories cloned beside each other),
# and the one Claude is in now.
repos() {
  {
    git -C "$root" rev-parse --show-toplevel 2>/dev/null
    [ -n "$cwd" ] && git -C "$cwd" rev-parse --show-toplevel 2>/dev/null
    [ -n "$root" ] && find "$root" -mindepth 2 -maxdepth 3 -name .git 2>/dev/null |
      while IFS= read -r g; do dirname "$g"; done
  } | sort -u
}

# One line per repository with uncommitted changes or untracked files,
# ignoring docs-only edits; clean repositories add nothing.
fingerprints() {
  repos | while IFS= read -r r; do
    h=$(
      cd "$r" 2>/dev/null || exit
      git diff HEAD -- . ':(exclude)*.md' 2>/dev/null
      git ls-files --others --exclude-standard -- . ':(exclude)*.md' 2>/dev/null |
        while IFS= read -r f; do [ -f "$f" ] && shasum "$f"; done
    )
    [ -n "$h" ] && echo "$r $(printf '%s' "$h" | shasum | cut -d' ' -f1)"
  done
}

empty=$(printf '' | shasum | cut -d' ' -f1)
hash=$(fingerprints | shasum | cut -d' ' -f1)

# Already continuing because of this hook: record the post-verification state
# (it may include fixes or a commit) and let Claude stop.
if [ "$(field stop_hook_active)" = "true" ]; then
  echo "$hash" > "$state"
  rm -f "$committed"
  exit 0
fi

changed=false
[ -f "$committed" ] && changed=true
[ "$hash" != "$empty" ] && [ "$(cat "$state" 2>/dev/null)" != "$hash" ] && changed=true
[ "$changed" = true ] || exit 0

echo "$hash" > "$state"
rm -f "$committed"

cat >&2 <<'EOF'
Code changed since the last verification. Before finishing, prove the change works by running it, not by re-reading it. If the repository has a run-and-observe skill (.claude/skills/run-*/SKILL.md), follow it; otherwise use its AGENTS.md or CLAUDE.md for how to run things. Run the tests that cover it, exercise the real entry point (route, job, script), and check side effects (DB rows, logs) where relevant. Try one failure or edge case too. Fix anything that fails and re-run. End with a short Verification section listing each command you ran and the key lines of its actual output, plus anything you could not verify and why. If this turn made no code changes of its own, or the change has no runtime behavior, say so in one line and stop.
EOF
exit 2
