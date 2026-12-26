---
system: ui-backend-impeller/core
test-system: ui-backend-impeller/core/tests
brief: ../lane-cl-stack-ui-impeller-ui4-5d3a/docs/capabilities/ui.md
---

# ui-backend-rendered: text input in the core of the self-drawn ui backend (slice UI4, cl-stack#1239)

Implement the section "UI4 contract (text input)" of the brief (`docs/capabilities/ui.md` of cl-stack), all of it but "The window", which is a run of its own (`task-window.md`). Read the whole section, and for its background "UI3 contract, the core (`ui-backend-rendered`)" and "What UI4 gets". The sealed tests are in `tests/core/`; the new ones are the files `text-*`. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## Before the start

`src/core/package.lisp` exports every name and `src/core/rules.lisp` has the new tables and rules: both are part of the contract, so change a rule only with a reason written to `notes.md`. `cl-stack-unicode` (package `unicode-protocol`) comes with canvas-protocol and is on purpose not named in the `.asd` for now: the sealed case `cffi-comes-with-canvas-protocol-only` lists the direct dependencies, and the question is with the owner. Use its exports; do not add the line.

## What to build

1. **The editing model**, one or two files of its own that know no node, no run and no drawing: a text, a selection and an edit in; a text, a selection and an undo record out. Not exported. `text-edit-test` and `text-undo-test` show most of it.
2. **`src/core/stubs.lisp` is replaced**: delete it and its line in the `.asd`, put each function and action where it belongs. A docstring on every export. `:edit-binding` words are checked when the backend is made.
3. **Lines and places**: paragraphs with their direction, clusters, the caret and what it leans on, selection rectangles, hits, scrolling. The layout goes by paragraph (the counting cases). Drawing uses the same places. The private `word-around` goes.
4. **Entering**: `:text`, the clipboard keys, the program's answer, then composition, the host's calls, the restoration record.
5. **Secrets** last, over all of it: `text-secret-test` looks in every place.
6. The README's text on text input and its keys.

The goldens and every other case of UI3 stay green and unedited: a line without a character from right to left is drawn exactly as before.

Not in this run (do not build): the window and SDL; typing a date; a caret for agents; completion and spelling; a blinking caret; accessibility; Command keys on macOS; the demo; the release version (it stays `0.1.0`).

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library. The core loads and passes its tests with no native library of its own on the load path; do not touch `src/window/`.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`, with per call `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. The whole suite: `cl-repo.cmd test --system ui-backend-impeller/core`, in a fresh process.
- **One named `lisp-image` connection per step**, its name starting `ui4-5d3a-`. Source registry: this checkout first, then the newest version directory of each system under `C:\Users\egao1\.local\share\cl-repository\systems\`. No full suite inside it. Kill the image before you return and check that it is gone. Never stop the shared MCP server.
- **The person's desktop.** This run opens no window and uses the recording host's clipboard only.
- **Tests are sealed.** Do not edit any file under `tests/` that exists now, the two task files or the brief. A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files under `tests/core/`, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` in `src/`, and no catch-all handler but where the brief of UI3 has one.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
