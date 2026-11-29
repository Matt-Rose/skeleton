---
description: Bring one downstream project up to date with this skeleton, merging its local changes rather than overwriting them
argument-hint: "<path to the project, e.g. ~/src/myproj>"
---

Sync the project at $ARGUMENTS with this skeleton. Treat it like merging a pull request into
someone else's repository: the project's local changes are deliberate until shown otherwise,
and nothing of theirs gets lost.

1. **Look first.** In the project, `git status` must be clean and up to date with its remote.
   Pull if it's behind; stop if it's dirty, because that's someone's work in progress. Find
   its `Project tier:` line in `CLAUDE.md`. If there isn't one, work out the likely tier from
   how the project actually runs (one session? work orders and executors? phases?), and ask
   the owner to confirm before going on. Don't guess.
2. **Try the guarded sync:** `./bootstrap.sh --sync <project>` (with `--tier N` only when the
   line is missing and the owner has confirmed N). If it refuses, it has written nothing and
   lists the shared files with local edits.
3. **Classify every local change** in each refused file. Diff it against this skeleton's
   current version and against the closest version the skeleton ever shipped
   (`git log --follow -p -- <path here>`). Each change is one of:
   - **Project knowledge** (lessons, worked examples, conventions, constraints): move it to
     the project's own files. Lessons go in `LESSONS.md`, conventions and constraints in
     `CLAUDE.md`, decisions in `decisions.md`. Then the shared file can be replaced.
   - **An improvement the skeleton should have:** list it for the owner as a candidate to
     bring back here. Don't edit the skeleton during a sync.
   - **Superseded:** the skeleton's current version already covers it. Say where.
   - **A deliberate local override:** the project needs to differ. Record the override in the
     project's `CLAUDE.md` (which `STANDING.md` says wins), not in the shared file, where the
     next sync would lose it.
   When you're unsure which it is, ask the owner rather than drop anything.
4. **Apply.** Make the moves in the project and commit them on their own, before the sync,
   so the history shows where each piece went. Then re-run the sync. If a file still refuses
   only because what's left in it is superseded, use `--force` and say so in the report.
5. **Finish by hand.** Follow bootstrap's notes. Merge missing hook wiring into the
   project's own `.claude/settings.json` from this repo's `project-settings.json`, keeping
   everything already there. Add the `Project tier:` line if it was missing. Leave the
   project's own commands and agents alone, but note any that duplicate a shipped one under
   another name.
6. **Check, commit, push.** In the project, run `pixi run check` if it has one. Read the
   shared files' diff for anything that now contradicts its `CLAUDE.md`, and resolve it the
   same way as step 3. Commit with a message saying which skeleton commit it was synced to
   and what moved where, then push.
7. **Report:** each shared file as updated, unchanged, merged (and what moved where) or kept
   as an override; the candidates to bring back into the skeleton; anything waiting on the
   owner; and the commits made in the project (short hash and subject).

One project per run. Don't change this skeleton during a sync. Bring any candidates back
afterwards as ordinary skeleton changes.
