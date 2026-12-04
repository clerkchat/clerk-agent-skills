---
name: upgrade-package
description: Upgrades an npm dependency end to end in a Node or TypeScript repository - learns the repo's package manager and checks, maps who uses the package, reads the changelog for breaking changes, bumps it, fixes call sites, and verifies with types, tests, and a real run. Use when asked to upgrade, bump, or update a package, move to a new major, or fix a dependency CVE.
argument-hint: <package>[@<version>] [more packages...]
---

# Upgrade a package

For repositories in the npm ecosystem (npm, Yarn, pnpm, Bun). Input: one or
more package names, each with an optional target version. No version means the
latest stable release. For a CVE, the target is the lowest patched version
unless the user asks for more.

Work through the phases in order. Stop and report back at any **Stop** below.
Do not commit or push unless the user asks.

## 0. Learn the repository

Read the repository's agent instructions (`AGENTS.md`, `CLAUDE.md`, and any
file they import) and the root `package.json`. Record:

- **Package manager**, from the lockfile and config:

  | Signal                                   | Manager     |
  | ---------------------------------------- | ----------- |
  | `yarn.lock` and `.yarnrc.yml`            | Yarn Berry  |
  | `yarn.lock` without `.yarnrc.yml`        | Yarn 1      |
  | `pnpm-lock.yaml`                         | pnpm        |
  | `package-lock.json`                      | npm         |
  | `bun.lock` or `bun.lockb`                | Bun         |

  If instructions say to invoke it a particular way (`corepack yarn`), do so.
- **Workspaces**: the `workspaces` field or `pnpm-workspace.yaml`. Note which
  workspaces ship separately (their own Dockerfile or image), because a bump
  there changes that artifact.
- **Node engine**: `engines.node` in root `package.json`, `.nvmrc`, or
  `.node-version`.
- **Default branch**: `git symbolic-ref refs/remotes/origin/HEAD`.
- **The repository's own commands** for each of: typecheck, lint, format,
  stricter type checks, unit tests (one file), integration tests, build, and
  booting each app. Prefer what the instructions document over guessing from
  script names. Note warnings the instructions give (for example a `test`
  script that does not run tests, or tests that must not run in parallel).
- **A run skill**, if the repository has one (a skill for booting and driving
  the app). Phase 7 uses it.

Use these in place of the generic commands below wherever they differ.

### Command reference

| Task                  | npm                          | Yarn Berry                     | Yarn 1                      | pnpm                          |
| --------------------- | ---------------------------- | ------------------------------ | --------------------------- | ----------------------------- |
| Who pulls it in       | `npm ls <pkg> --all`         | `yarn why <pkg> --recursive`   | `yarn why <pkg>`            | `pnpm why <pkg> -r`           |
| Registry info         | `npm view <pkg> <fields>`    | `yarn npm info <pkg> --fields` | `yarn info <pkg>`           | `pnpm view <pkg> <fields>`    |
| Upgrade everywhere    | `npm install <pkg>@<v> -w <ws>` | `yarn up <pkg>@<v>`         | `yarn upgrade <pkg>@<v>`    | `pnpm update -r <pkg>@<v>`    |
| Collapse duplicates   | `npm dedupe`                 | `yarn dedupe <pkg>`            | `npx yarn-deduplicate`      | `pnpm dedupe`                 |
| Force a version       | `overrides`                  | `resolutions`                  | `resolutions`               | `pnpm.overrides`              |

Fields worth fetching: `version`, `versions`, `peerDependencies`, `engines`,
`dependencies`.

## 1. Map the package

For each package:

```bash
grep -n '"<pkg>"' package.json */*/package.json   # adjust to the workspace globs
<who pulls it in>
<registry info>
```

Record:

- **Where it is declared**: which workspaces, and whether it is a `dependency`
  or `devDependency`.
- **Forced versions**: an entry in the manager's override field (see the table)
  pins the version for the whole tree and overrides what you set elsewhere.
- **Current to target**: is it patch, minor, or major? A `0.x` minor counts as
  major.
- **Peers and engines**: the target's `peerDependencies` (does it need a newer
  `typescript`, framework, or `rxjs`?) and `engines.node` against the
  repository's Node engine from phase 0.
- **Siblings that move together**: packages versioned in lockstep, such as
  `@nestjs/*`, `@opentelemetry/*`, `@aws-sdk/*`, `vitest` and `@vitest/*`,
  `@angular/*`, `react` and `react-dom`, `@types/<pkg>`. Bump them in the same
  change or the tree splits.
- **Patches**: if the repository uses `patch-package` or the manager's patch
  feature (`patches/<pkg>+*.patch`, `.yarn/patches/`, `pnpm.patchedDependencies`),
  the patch must be regenerated for the new version or dropped if upstream
  fixed it.

### The 10 package cap

Count the entries you will change in `package.json` files (direct deps,
`@types`, lockstep siblings, peers you are forced to bump, override entries).
Transitive churn in the lockfile does not count.

**Stop** if the count is over 10. Report the list and propose how to split it
into smaller upgrades (usually: peers first, then the package).

## 2. Read what changed

Read release notes for every version between current and target, not only the
target:

```bash
gh release list -R <owner>/<repo> --limit 50
gh release view <tag> -R <owner>/<repo>
```

Fall back to `CHANGELOG.md` in the package's repository or its migration guide.
For a major, find the official migration guide and read it in full.

Write down each breaking change, deprecation, and default change as a short
list. This list drives phase 3 and goes into the PR description.

## 3. Find usage in the codebase

```bash
grep -rnE "from '<pkg>(/[^']*)?'|require\('<pkg>|import\('<pkg>" <source dirs> \
  --include='*.ts' --include='*.tsx' --include='*.mts' --include='*.js' --include='*.mjs'
```

Also check config and non-import usage: framework and test configs, build
configs, `Dockerfile`s, `package.json` scripts, and code generators.

For each breaking change from phase 2, list the call sites it hits. If one
change touches more than about 20 call sites, or changes runtime behavior
(defaults, retry semantics, serialization, timeouts) in a way the code relies
on, **Stop** and show the user the plan before editing.

## 4. Bump

Use the upgrade command from phase 0 for the package and every lockstep sibling,
then collapse duplicates.

- Keep the specifier style already used for that entry (exact `4.1.0` vs caret
  `^4.1.0`).
- For a transitive-only package (common for CVEs), prefer bumping the direct
  parent. Use an override only when the parent has no fixed release, and scope
  it to the vulnerable range where the manager allows (`"ws@~8.17.1": "8.21.3"`)
  rather than the bare name.
- If an existing override pins the package, update or remove it, and say which.
- Afterwards, confirm with the "who pulls it in" command that only the intended
  version(s) remain.

## 5. Update the code

Fix each call site from phase 3. Follow the repository's conventions from its
agent instructions. Do not refactor beyond what the upgrade needs. Remove
workarounds that the new version makes unnecessary (shims, patches,
`@ts-expect-error` for old typings), and say which ones.

## 6. Check

Run the repository's checks from phase 0 in this order and fix what breaks:

1. Typecheck the whole repository (`npx tsc --noEmit -p tsconfig.json` if
   nothing else is documented).
2. Lint and format, with the same strictness as CI (CI often fails on
   warnings).
3. Stricter type checks, if the repository has them.
4. Build every workspace that declares the package and ships separately.

Then tests. Run only the test files that cover the importing code, found from
phase 3, using the repository's single-file test command. Run the integration
suite for those paths too if the package talks to a database, cache, queue, or
other network service. Respect any rule against running test processes in
parallel.

A test failure is never "probably unrelated" without proof: re-run that file on
the default branch to show it fails there too.

## 7. Verify at runtime

Phase 6 proves the code compiles and the tests pass. This phase proves the new
version behaves the same in the running app. If the repository has a run skill,
use it for booting apps, sending authenticated requests, and reading logs;
otherwise use the boot commands from phase 0. This section says *what* to check.

### 7a. Write the check plan before running anything

Build a table with one row per behavior to check. Rows come from three sources:

1. **Every call site edited in phase 5.**
2. **Every breaking or default change from phase 2** that touches code we use,
   even if no edit was needed. These are the silent ones.
3. **One smoke row per app that loads the package** (see 7b).

| # | Behavior | Trigger | Expected observation | Covered by |
| - | -------- | ------- | -------------------- | ---------- |
| 1 | Trace carries `teamId` | `POST /v2/ai/...` with a test team | log line `flush ok`, trace attrs include `teamId` | runtime |
| 2 | `retry` default changed 3 to 0 | n/a, we pass `retry: 3` explicitly at `foo.ts:42` | n/a | reasoning, cite line |

- **Behavior**: one sentence, specific to this repository.
- **Trigger**: an exact request, job, or command, not "exercise the feature".
- **Expected observation**: something you can see. A status code plus body
  field, a log line, a DB row, a job state, process output.
- **Covered by**: `test <file>` only if that test actually runs the code path
  against the real package (not a mock of it). Otherwise `runtime`. Use
  `reasoning` only when the row cannot change behavior, and cite the line.

Show the plan to the user if it has more than 8 runtime rows.

### 7b. Find which apps load the package

The package often reaches apps through a shared library, so search for where
the importing modules are used from each app's entry point. Each matching app
gets a smoke row: it boots, the startup log shows no `error`, no new
deprecation warning, and no `ERR_REQUIRE_ESM` or `MODULE_NOT_FOUND`. A worker
or background app counts even if no request path uses it.

### 7c. Confirm the new version is the one that loads

Before the runtime checks, in each affected workspace:

```bash
node -p "require('<pkg>/package.json').version"
node -e "require('<pkg>')"          # catches ESM-only and missing-export breaks
```

The first must print the target version. If not, an override or a nested copy
won the resolution, so go back to phase 4. For an ESM-only package use
`node --input-type=module -e "await import('<pkg>')"` for the second.

### 7d. Run each row against both versions

For each `runtime` row:

1. Run the trigger on the upgraded branch and record the observation.
2. If the result is not obviously right, or the row is a default change, run
   the same trigger on the default branch (`git stash` or a worktree) and
   compare. A difference is a finding, even if neither output is an error.

Fill in the observed column with real output: the status code, a trimmed
response or log excerpt, the row from the DB. "Works" is not an observation.

### 7e. Done means

- Every row has an observation or a cited reason it needs none.
- Every app from 7b booted clean.
- No row differs from the default branch unless the difference is intended and
  explained.

If a row cannot run here (needs a real third-party account, unavailable
infrastructure, prod data), mark it `not verified` with the reason and keep it
in the report. Never drop a row because it was hard to run.

### By package kind

Use these as the minimum rows for common kinds of package:

- **Framework or HTTP layer** (NestJS, Express, Fastify, `class-validator`,
  `class-transformer`, `zod`): one authenticated endpoint with a real token
  (200), the same without a token (401), one invalid body (400 with the same
  error shape as the default branch), and API docs render if the app serves
  them.
- **Frontend framework** (React, Next.js, Vue, Angular): build succeeds, the
  app loads in a browser with no new console errors, and one page per changed
  call site renders and handles one interaction.
- **Database** (`typeorm`, `prisma`, `pg`, `knex`, `drizzle`): build and run
  the migrations against a test database, one read and one write through a
  model touched by the upgrade, and one query built with the repository's query
  helpers.
- **Queues and caches** (`bullmq`, `ioredis`, `kafkajs`): enqueue a job, see the
  worker process it (log line plus final job state), and one failing job to
  confirm retry and backoff behave the same.
- **Third-party SDK** (`openai`, `@anthropic-ai/sdk`, `twilio`, `stripe`,
  `@aws-sdk/*`): one real call per method we use, with a sandbox or test key.
  If no key is available, check the outgoing request shape (URL, headers, body)
  against the default branch instead, and mark it `not verified` for the live
  call.
- **Build and test tooling** (`typescript`, bundlers, `vitest`, `jest`,
  framework CLIs): build every app and run the full unit suite, not just the
  affected files. No runtime rows beyond that.
- **Types only** (`@types/*`): phase 6 is enough. Say so in the report.

## 8. Report

Give the user:

- Package(s): old version to new version, and every `package.json` entry
  touched (count against the cap).
- Breaking changes found, and for each one what changed in the code or why
  nothing needed to.
- Removed patches, overrides, or workarounds.
- What ran and its outcome: typecheck, lint, stricter checks, builds, tests
  (with file list).
- The filled-in check table from phase 7, including every `not verified` row
  and why.
- Anything left for the user to decide.

Use the same content for the commit message and PR body if asked to commit.
Lead the message with *why* the change was needed (CVE ids, the removed API,
the upstream fix), and follow the repository's past upgrade commits for style.
