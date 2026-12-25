---
name: spotlight-review
description: Review which folders to add to macOS Spotlight Search Privacy on this Mac. Audits where the Spotlight index holds the most items, judges which folders are generated or third-party data, and stages links that the user drags into System Settings. Use only when the user explicitly asks for a Spotlight review.
disable-model-invocation: true
---

# Spotlight review

Work from the xdotfiles root. The script is `.agents/skills/spotlight-review/scripts/spotlight.sh`,
called `spotlight.sh` below; run it with `bash`. Reply in the user's language.

macOS has no supported command that edits Search Privacy. The script measures and stages links,
you judge the candidates, and the user decides and drags the links in System Settings.

## keep.txt

`local/keep.txt` in this skill folder lists folders the user wants to keep searchable, one path per
line (`~` allowed, `#` starts a comment line). It is git-ignored because it names private folders.
If it does not exist, create it; the script also creates it on every run. Every script run reads
it: the audit hides kept folders unless they grow, the rule scan leaves them out, and `--add` never
links them. Read it yourself too, and do not propose a kept folder or anything inside it.

## Rules

- Investigate read-only. Do not change Spotlight settings, run `mdutil -i` or `mdutil -E`, create
  `.metadata_never_index`, rename folders to `.noindex`, or delete or move any folder.
- Look at folder and file names, types and counts, not file contents. Never print secrets.
- sudo needs the user's password: ask the user to run sudo commands in their own terminal.
- Audit snapshots and exports name private folders. They stay in the state folder
  (`~/.local/state/spotlight-review`, or under `$XDG_STATE_HOME`); never copy them into this
  repository. `local/keep.txt` stays git-ignored; never commit it.

## 1. Collect

1. `bash spotlight.sh --audit` lists the deepest folders, anywhere, that hold at least 2000 indexed
   items, marked `NEW` or `+N` against the previous audit. It uses no rules, so it also finds new
   engines, SDKs and unpacked downloads. Excluded folders are not indexed and do not appear. The
   first run only saves a baseline.
2. Ask the user to export the current list in their terminal:
   `sudo mdutil -P /System/Volumes/Data > ~/.local/state/spotlight-review/volume-config.plist`
3. `SPOTLIGHT_VOLUME_CONFIG=~/.local/state/spotlight-review/volume-config.plist bash spotlight.sh --show-current`
   runs the rule scan (Unity `Library`, `build`, `Pods` and others, checked against Git) and prints
   the current list. Without the export, fixed folders that are already excluded show as
   `NO_RESULTS` and would be linked again.

## 2. Judge

Audit rows are leaves, so several rows can belong to one tree (for example many SDK subfolders).
For each row not covered by `keep.txt` (rows marked `(keep.txt)` grew; mention them only):

- Inspect it: `ls`, a few file names, marker files (`package.json`, `*.uproject`, `ProjectSettings`,
  `Podfile`, `pubspec.yaml`), `git -C <dir> check-ignore -q <dir>`, `git -C <dir> ls-files | head`.
- Choose the folder to exclude: the top of the generated or third-party tree, such as
  `/Library/Developer/CommandLineTools` rather than one SDK inside it, or a project's `www` or
  `build` rather than the project. Never propose `~`, `~/Library`, `~/Downloads`, `~/Documents`, a
  project root, or a folder that also holds the user's own documents, notes or source code.
- **exclude**: build output, dependency and package caches, SDKs and toolchains, engine caches
  (Unity `Library`; Unreal `Intermediate`, `Saved`, `DerivedDataCache`), simulator and emulator data,
  app-internal data (caches, logs, sync state).
- **keep**: the user's documents, notes, source code, design assets, and reference material they search.
- **ask**: anything unclear, such as unpacked downloads and offline documentation.
- Hidden (dot) folders are never indexed and need no entry. An exclusion only hides a folder from
  Spotlight, Finder search and `mdfind`; builds, `rg` and IDE search are not affected.

## 3. Propose

Show one table: folder, indexed items, change, verdict and a one-line reason. List the rule scan's
Recommended folders as one group. Wait for the user's choices.

## 4. Stage

`SPOTLIGHT_VOLUME_CONFIG=<export> bash spotlight.sh --show-current --open --add <dir> [--add <dir> ...]`
links the Recommended folders and each `--add` folder in a temporary Finder folder, then opens it with
System Settings > Spotlight. If the user rejected a Recommended folder, tell them to delete its link
in Finder first. The user then clicks Search Privacy..., selects all links in Finder (Cmd+A), drags
them onto the list and clicks Done.

## 5. Verify

Ask the user to export the list again (step 1.2), then run the step 1.3 command. It lists staged
folders that are not on the list yet and removes the staging folder once all of them are.

## 6. Record

- Append folders the user wants to keep searchable to `local/keep.txt`, one path per line, only
  when the user asks for it. Folders judged "keep" for one review only are not written there; the
  next audit lists them again.
- When a new stack's folders keep coming back, propose a line for the `fixed` or `generated` table
  at the top of `spotlight.sh` (markers may use wildcards such as `*.uproject`). Edit it only after
  the user agrees.
