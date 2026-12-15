# Releasing PixelCap

The gate every feature release passes before it ships. Agreed with the owner 2026-12-14. The main `CLAUDE.md` still applies; for releases, this file wins.

## Who does what

| | Does |
|---|---|
| **ChatGPT** | Design: artwork, motion values, copy |
| **Antigravity** (`gemini-4-neon`, `thought_level` high) | The code, its tests, the test runs, and the security audit |
| **Claude** | Plans, briefs, checks every report against the code, writes the three reports, merges and releases |
| **Owner** | Reads the reports and says "release it" |

Claude sends work to Antigravity with `delegate_task`, in its own worktree. Independent work runs in parallel, as separate tasks, and stays out of the owner's chat. Claude doesn't take a report on trust: it reruns or spot-checks the claims that matter.

## When the gate applies

Every new feature or minor version (v0.12.0, v1.0.0). A patch that fixes a bug and adds nothing (v0.11.1) needs the testing report only, unless it touches the updater, the charge limit or anything that reads files or the network: then the full gate.

## The gate, in order

1. **Build and test** (Antigravity): the feature, its tests, `make test` three times, `make build`, CPU and memory if anything moves.
2. **Security audit** (Antigravity, a separate read-only task): the brief below.
3. **Pull request** (Claude): open one for the branch, so CI, CodeQL and CodeRabbit run. If CodeRabbit doesn't start by itself, comment `@coderabbitai review`; do the same after the fixes. All three must finish without errors on the final code, fixes included, before the reports are written. A skipped or rate-limited CodeRabbit review shows green but doesn't count: read its comment.
4. **Verify** (Claude): rerun the tests once, check every finding from the audit, CodeRabbit and CodeQL in the code, and fix or send back anything real.
5. **Three reports** (Claude): one file, `Reports/vX.Y.Z.md`, with the sections below. Shown to the owner before anything is merged.
6. **Release** (Claude): only after the owner says "release it", as in `Design/Phase5/CLAUDE.md` §8.

`Reports/` is not in git. The repo is public, and a security report can describe a hole before it's fixed.

## Review bots

Free, because the repo is public. They add to the Antigravity audit and don't replace it.

- **CodeRabbit** reviews pull requests. Its comments are public. Use it on finished features, on bug fixes (once), and always for the updater or the charge limit. Not on unfinished work, or on changes to documents or artwork only.
- **CodeQL** scans every push and pull request, and weekly. Results are in the repo's Security tab.
- **Secret scanning** blocks pushes that contain a known kind of key.
- Their comments are suggestions, not instructions. Claude checks each one in the code first.

## The reports

**Testing:** where each run happened and on which commit, passed, failed and skipped counts, why anything skipped, `PixelCapCore` coverage, and what changed since the last release. Anything not tested says so.

**Security:** what was audited, each finding with its severity, whether Claude confirmed it in the code, and what was done about it. Findings that turned out wrong say why.

**Product quality:** does it match the approved design, is it calm and readable, CPU, memory and app size against their budgets, older screenshots unchanged, accessibility (VoiceOver, Reduce Motion, Low Power Mode), and known rough edges.

Each ends with one line: ready, or not ready and why.

## Security audit brief (paste into `delegate_task`)

````text
You are the security reviewer for PixelCap, a macOS menu bar app (Swift, public repo). READ-ONLY: change no files, run nothing that writes, no network requests beyond git. Don't launch the app or change charge settings. No subagents.

Read CLAUDE.md (sections 1, 4, 5.2, 5.5, 5.6) and .claude/skills/ponytail/SKILL.md first.

Audit the changes from <last release tag> to <branch>, and anything they call. Always also look at: the updater (Updater.swift, Update.swift: downloads, signature, swap), the charge limiter (PowerUILimiter.swift, PixelCapBridge), stored files (Stores.swift), and the release workflow.

Look for: ways to install an unsigned or older app, unbounded downloads or files, unsafe file paths or permissions, secrets in git or logs, data about the owner leaving the Mac, crashes from bad input, a limit left in a bad state, new network requests, new dependencies.

REPORT, most severe first: file and line, what's wrong, a concrete way it goes wrong, severity (critical, high, medium, low), and a suggested fix. Say what you checked and found fine. Don't claim anything you didn't read.
````
