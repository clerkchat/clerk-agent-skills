---
name: pr-description
description: Writes the title and body of a pull request in Clerk's format, filling the repository's own PR template when it has one. Use whenever opening, drafting, or editing a pull request, including before running gh pr create or gh pr edit.
---

# Write a PR description

The description is for a reviewer who has not seen the work. It says why the
change exists, what it does, what it changes for existing behavior, and how it
was verified. It does not restate the diff.

## 1. Find the template

Look in this order and use the first that exists:

```bash
ls .github/pull_request_template.md .github/PULL_REQUEST_TEMPLATE.md \
   pull_request_template.md docs/pull_request_template.md 2>/dev/null
ls .github/PULL_REQUEST_TEMPLATE/ 2>/dev/null   # several templates: pick the one that fits
```

If the repository has none, check the organization default:

```bash
gh api repos/<org>/.github/contents/.github/pull_request_template.md --jq .content | base64 -d
```

If there is still none, use the default layout in section 5.

## 2. Gather what changed

```bash
git log --oneline <base>..HEAD
git diff --stat <base>...HEAD
git diff <base>...HEAD
```

`<base>` is the branch the PR targets (usually the default branch). Read the
diff, not only the commit messages. Note:

- why the change was needed (bug, request, incident, removed API, CVE)
- each distinct part of the change
- anything that behaves differently for existing callers or users
- feature flags or other gating, and their default
- migrations, new environment variables, new infrastructure, deploy order
- cost or performance effects (query time, payload size, call volume)
- what you actually ran to verify it, and what you could not verify

## 3. Fill the template

- Keep every heading of the template, in its order.
- Replace placeholder text (`> Description here`, `What manual testing...`)
  with real content. Never leave placeholder text in the final body.
- A section that does not apply gets `None.`, not deletion.
- Checklists: keep every box. Tick (`- [x]`) only boxes that are true for this
  diff. If the diff adds a migration, tick the migrations box; if it reads a new
  environment variable, tick that box and name the variable. Never tick a box
  you have not checked.
- "Type of change" style lists: tick the one or ones that apply.

## 4. Writing rules

- **Lead with why.** The first sentence says what problem this solves or what
  it enables. Link the issue, thread, or incident if there is one, but the
  description must stand on its own without the link.
- **Bullets for distinct parts**, each with a short **bold lead-in** naming the
  part (`**Filters:** ...`, `**Migration:** ...`). Nest a bullet for detail
  that belongs to one part. One idea per bullet.
- **Call out changes to existing behavior** explicitly, under their own lead-in
  (`**Change to existing X:** ...`), and say whether results change.
- **Gating:** name the flag, who it applies to, and its default.
- **Numbers over adjectives.** "8 to 10 s on the largest team, about 1.1 s
  without" beats "much faster".
- **Testing is evidence.** List what was run (test files, commands, requests)
  and what was observed. List what was not verified and why. "Tested locally"
  alone is not acceptable.
- **Manual testing needs visual evidence.** When a change was tested by hand
  (UI, a flow in the app, a call or message), put a GIF or screen recording
  of the result in the Testing section, with a line saying what it shows.
  Prefer a recording over a screenshot: it shows the flow working, not just
  its end state. Use a screenshot only for a static result. For a UI change,
  show before and after. Upload it as in section 7.
- Name code by its real identifiers in backticks (`Runs.whereMemoryInWindow`,
  `GET /memory/classifier-tags`).
- No em dashes. Use a colon, comma, parentheses, or a new sentence.
- No filler ("This PR...", "In this change we..."), no file-by-file tour, no
  ticket-only description.
- Keep it as short as the change allows. A one-line fix gets a few sentences.

## 5. Default layout (no template)

```markdown
## Description

<why, then what, as bullets with bold lead-ins>

## Testing

<what was run and observed; GIFs or recordings (or screenshots) of manual tests;
what was not verified>

## Risks and rollout

<behavior changes, flags, migrations, env vars, deploy order; or "None.">
```

## 6. Title

Imperative mood, under about 70 characters, says what the change does
(`Filter log search runs by classifier tags`). No prefix tags unless the
repository's history uses them (check `gh pr list --state merged --limit 20`).

## 7. Open or update the PR

Write the body to a temporary file and pass it with `--body-file`, so Markdown
and checkboxes survive shell quoting:

```bash
gh pr create --title "<title>" --body-file <tmpfile>   # new PR
gh pr edit <number> --body-file <tmpfile>              # existing PR
```

Append any attribution lines your harness or the repository's instructions
require, at the end of the body. When asked only to draft, show the title and
body and do not run `gh`.

### Attach screenshots and recordings

`gh` cannot upload attachments, and a cloud session may push only to its own
branch. So commit the media to the PR branch, link it by that commit's SHA,
and remove it in the next commit. The PR's net diff stays clean, and the link
keeps working after merge because GitHub keeps the PR's commits.

```bash
mkdir -p .pr-evidence
cp <screenshots> .pr-evidence/          # e.g. from a headless Playwright run
git add .pr-evidence && git commit -m "Add PR evidence"
sha=$(git rev-parse HEAD)
git rm -rq .pr-evidence && git commit -m "Remove PR evidence"
git push
```

Then reference each file in the Testing section:

```markdown
![Settings page after the change](https://github.com/<owner>/<repo>/blob/<sha>/.pr-evidence/settings-after.png?raw=true)
```

- Prefer a short GIF over a PNG screenshot: both render inline, and a GIF
  shows the interaction. An MP4 shows only as a link, so convert it to a GIF
  (for example `ffmpeg -i in.mp4 -vf "fps=10,scale=800:-1" out.gif`).
- Keep files small (crop to the relevant area, under a few MB each).
- Never capture secrets, tokens, or real customer data. Use test accounts.
- If you could not capture evidence for a manual test, say so in the Testing
  section and tell the user what to attach.
