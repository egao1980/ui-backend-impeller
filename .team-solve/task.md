---
system: ui-backend-impeller
test-system: ui-backend-impeller/tests
brief: ../lane-ledger-ui-impeller-ui5-7a9c/contract-window.md
---

# ui-backend-impeller: the accessibility tree of the window for Windows (slice UI5, cl-stack#1240)

Implement the brief, "UI5 contract, the window (AccessKit on Windows)", all of it. Read it whole, and for its background "UI5 contract, the core" (`contract-core.md`, beside the brief) and the UI3 contract of the window in `docs/capabilities/ui.md` of cl-stack. The sealed tests are in `tests/window/`; the new ones are the files `access-*` and `uia-client.ps1`. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## Before the start

Read `step-rules.md` in the ledger directory (`D:\work\cl-workspace\lane-ledger-ui-impeller-ui5-7a9c\step-rules.md`): it holds for every step.

`src/window/package.lisp` exports every name. `src/window/accessibility.lisp` has three stubs. The `.asd` has the dependency and the test files. Five cases of `access-words-test` pass from the start: they compare the tables of the core with those of the layer.

`cl-stack-accesskit` 0.24.0.0 is not published. Every run of the suite needs the local checkout, `D:\work\cl-workspace\cl-stack-accesskit`, which is read only. In one PowerShell call, from `D:\work\cl-workspace`:

```powershell
$env:Path = "$HOME\.roswell\bin;$env:Path"
$env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"
$env:CL_SOURCE_REGISTRY = '(:source-registry (:directory "D:/work/cl-workspace/cl-stack-accesskit/") :ignore-inherited-configuration)'
pwsh scripts/run_cmd.ps1 -C lane-ui-backend-impeller-ui5-window-7a9c -- cl-repo.cmd test --system ui-backend-impeller
```

A run takes five to seven minutes. `check-feature.sh` and its `.ps1` twin need the same three variables.

## What to build

1. **The translation**: `impeller-accessibility-data` and `impeller-accessibility-request`, pure, in a file that names nothing of `cl-stack-accesskit`. The rest of `access-words-test` is green after it.
2. **The adapter's life**: made after the window and before the event watch, freed as a step of `close-session`; `:adapters` in `impeller-backend-resources`; `impeller-accessibility-statistics`. The native part is in a file of its own. The platforms are named in one place.
3. **The tree function**, with "nothing yet" and what is owed. Read the two traps in the brief.
4. **Updates**: `host-accessibility-changed` marks, the end of the turn sends.
5. **Requests**: the bounded queue, the wake, performing before the step.
6. **Errors**: kept, warned of once, tried again after a turn that did something.
7. The README's text on accessibility: Windows only, what a person's screen reader gets, the statistics, the limits.

`not-implemented` goes. Every export keeps its docstring. The old cases stay green and unedited.

Not in this run (do not build): anything in `src/core/`; other platforms; the frozen trees; changes in `cl-stack-accesskit` or `ui-protocol`; a way to say that a client has gone; the demo; the release version.

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library. Do not touch `src/core/` or `tests/core/`.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`.
- **One named `lisp-image` connection per step**, its name starting `ui5-7a9c-`. No full suite inside it. Keep calls short: the server is shared. Disconnect before you return and check that the process is gone. Never stop the shared MCP server.
- **The person's desktop.** Nothing takes the focus from their window, sends keys or pointer events, or starts a screen reader. A UI Automation client looks only at a window of the test's own process, from its HWND. **It must have `AutoSetFocus` off**, as `uia-client.ps1` has: otherwise Windows brings even a hidden window to the front at `Invoke`. So no .NET client, no `SetFocus`, and no other client than that script.
- **Tests are sealed.** Do not edit any file under `tests/` that exists now, this task file or the brief. A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files under `tests/window/`, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` in `src/`. Handlers for every `error` only at the four places the brief names. No text of a secret or of a field in any condition, warning, log or printed object.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
