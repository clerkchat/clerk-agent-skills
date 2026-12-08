# clerk-agent-skills

Agent skills shared across Clerk repositories, published as a Claude Code
plugin marketplace named `clerk`. Skills that only make sense in one repository
stay in that repository's `.claude/skills/`.

## Plugins

| Plugin        | Skills                              | Hooks             |
| ------------- | ----------------------------------- | ----------------- |
| `engineering` | `pr-description`, `upgrade-package` | verification gate |

### Verification gate

`engineering` ships a `PostToolUse` (Bash) and `Stop` hook,
`hooks/require-verification.sh`, that runs in cloud sessions only
(`CLAUDE_CODE_REMOTE=true`). It blocks a stop and asks the agent to run the
change for real and report the output, following the repository's
`.claude/skills/run-*/SKILL.md` if it has one, when either:

- a `git commit` succeeded since the last verification, in any repository, or
- the uncommitted code, ignoring `*.md`, differs from what was last verified
  in any repository the session can reach: the one containing the session's
  top-level folder, every checkout up to two levels below it, and the one the
  agent is in when it stops.

It fires once per change, so a turn that changes nothing stops normally. A
repository that still has its own
`.claude/hooks/require-verification.sh` keeps using that one, and the plugin's
copy stands down.

## Enable in cloud sessions

Add to the cloud environment's setup script (claude.ai/code, environment
settings). It runs before the session starts, so the plugin is loaded from the
first message:

```bash
claude plugin marketplace add clerkchat/clerk-agent-skills
claude plugin install engineering@clerk
```

## Enable for every session in a repository

Add to the repository's committed `.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "clerk": {
      "source": { "source": "github", "repo": "clerkchat/clerk-agent-skills" }
    }
  },
  "enabledPlugins": { "engineering@clerk": true }
}
```

Local sessions and cloud sessions on that repository then load the plugin.
This repository is private, so a session needs GitHub read access to it.

To install by hand instead:

```
/plugin marketplace add clerkchat/clerk-agent-skills
/plugin install engineering@clerk
```

Skills appear namespaced, for example `/engineering:pr-description`, and the
agent also loads them on its own when the task matches the skill's
description.

## Add or change a skill

1. Add `plugins/<plugin>/skills/<skill-name>/SKILL.md` with `name` and
   `description` frontmatter. The description decides when an agent loads the
   skill, so name the trigger in it.
2. Keep skills repository-agnostic: have them read the target repository's
   `AGENTS.md` / `CLAUDE.md` for commands and conventions rather than
   hardcoding them.
3. Bump `version` in `plugins/<plugin>/.claude-plugin/plugin.json`.
4. Validate and try it locally:

   ```bash
   claude plugin validate .
   claude --plugin-dir ./plugins/engineering
   ```

5. Push to `main`. Local users pick it up with `/plugin marketplace update clerk`.

A new plugin also needs an entry in `.claude-plugin/marketplace.json`.
