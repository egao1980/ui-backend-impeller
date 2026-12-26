---
system: ui-backend-impeller/core
test-system: ui-backend-impeller/core/tests
brief: ../lane-ledger-ui-impeller-ui5-7a9c/contract-core.md
---

# ui-backend-rendered: accessibility as data in the core of the self-drawn ui backend (slice UI5, cl-stack#1240)

Implement the brief, "UI5 contract, the core (accessibility as data)", all of it. Read it whole, and for its background "UI3 contract, the core (`ui-backend-rendered`)" and "UI4 contract (text input)" in `docs/capabilities/ui.md` of cl-stack. The sealed tests are in `tests/core/`; the new ones are the files `access-*`. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## Before the start

Read `step-rules.md` in the ledger directory (`D:\work\cl-workspace\lane-ledger-ui-impeller-ui5-7a9c\step-rules.md`): it holds for every step.

`src/core/package.lisp` exports every name. `src/core/accessibility-words.lisp` has the tables, written for real: they are part of the contract, so change a row only with a reason written to `notes.md`. `src/core/host.lisp` has `host-accessibility-changed`, but nothing calls it. `rendered-counts` has `:accessibility`, but nothing counts it. The five cases of `access-words-test` pass from the start.

## What to build

1. **`src/core/accessibility.lisp`**: the stubs and `not-implemented` go. Split it into files by subject (nodes, text, updates, requests) if it grows. A docstring on every export.
2. **The node object.** Keep the node a backend is given at create and at set; names and roles come from `ui:node-name` and `ui:node-role`, secrets from `ui:ui-node-secrecy` and `ui:ui-told-prop`.
3. **The tree**: nodes, parts, ids, bounds, focus, modal surfaces.
4. **Text**: `rendered-text-lines` first, from the places UI4 draws with, then the runs. What a paragraph gives is kept with the paragraph.
5. **Updates**: know what may have changed, make only that, compare, answer. A whole tree made for each update does not pass the counting cases.
6. **Telling the host**, at the end of a commit and of an event.
7. **Requests**, through the rules and the handlers that input uses.
8. **Secrets** last, over all of it: `access-secret-test` looks in every place.
9. The README's text on accessibility: what the core gives and takes, and its limits.

The goldens and every other case of UI3 and UI4 stay green and unedited.

Not in this run (do not build): the window, `cl-stack-accesskit` and anything native; the frozen trees (`access-goldens.sexp`, written after the review); `drawing-view` and `tray`; a caret for agents; typing a date; the demo; the release version.

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library. Do not touch `src/window/` or `tests/window/`.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`, with per call `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. The whole suite: `cl-repo.cmd test --system ui-backend-impeller/core`, in a fresh process.
- **One named `lisp-image` connection per step**, its name starting `ui5-7a9c-`. No full suite inside it. Keep calls short: the server is shared, and a long one holds up others. Disconnect before you return and check that the process is gone. Never stop the shared MCP server.
- **The person's desktop.** This run opens no window, starts no screen reader and uses the recording host's clipboard only.
- **Tests are sealed.** Do not edit any file under `tests/` that exists now, this task file or the brief. A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files under `tests/core/`, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` in `src/`, and no catch-all handler but where the brief of UI3 has one. No text of a secret or of a field in any condition, log or printed object.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
