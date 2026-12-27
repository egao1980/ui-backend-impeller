---
system: ui-backend-impeller
test-system: ui-backend-impeller/tests
brief: ../lane-ledger-ui-impeller-ui6-5e2b/contract-ui6.md
---

# ui-backend-impeller: tray, several windows, drops, drawings, platforms (slice UI6, cl-stack#1241)

Implement the brief, "UI6 contract". Read it whole, and for its background the UI3, UI4 and UI5 contracts in `docs/capabilities/ui.md` of cl-stack. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## Before the start

Read `step-rules.md` in the ledger directory (`D:\work\cl-workspace\lane-ledger-ui-impeller-ui6-5e2b\step-rules.md`): it holds for every step.

`src/core/package.lisp` and `src/window/package.lisp` export every new name. The core has no stub any more. The one of the window is in `src/window/platform-stubs.lisp`; the file goes when it is built. `host-activate-window` and `host-trays-changed` in `src/core/host.lisp` are final.

In one PowerShell call, from `D:\work\cl-workspace`:

```powershell
$env:Path = "$HOME\.roswell\bin;$env:Path"
$env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"
pwsh scripts/run_cmd.ps1 -C lane-ui-backend-impeller-ui-impeller-ui6-5e2b -- cl-repo.cmd test --system ui-backend-impeller/core
```

The core's suite is `ui-backend-impeller/core`, the window's `ui-backend-impeller`.

## What to build

In the brief's "Order of work". The core's part, 1 and 2, needs no native package. Not in this run: any change of `names-and-roles-are-ui-protocols` or `a-gallery-program-is-drawn` (asked), accessibility on macOS and Linux, the demo, the release version.

## Sealed files

New in this slice, all of them:

- `tests/core/`: `ui6-support`, `ui6-tray-test`, `ui6-drop-test`, `ui6-drop-source-test`, `ui6-drawing-test`, `ui6-row-key-test`, `ui6-constrained-test`, `ui6-apple-test`, `ui6-windows-test`
- `tests/window/`: `ui6-windows-test`, `ui6-drop-test`, `ui6-platform-test`, `ui6-tray-test`, `ui6-tray-shown-test` (in `ui-backend-impeller/client-tests` on Windows, in `ui-backend-impeller/tests` elsewhere), `ui6-frame-time-test`

Changed in this slice, by order or with the owner's approval (cl-stack#1241): `tests/core/access-tree-test.lisp` (`a-tree-of-items`), `tests/core/access-goldens.sexp` (four trees), `tests/core/surface-test.lisp` (`a-node-the-core-refuses`), `tests/core/golden-test.lisp` (`every-widget-has-a-frozen-list`), `tests/window/window-test.lisp` (`what-it-can-do`), `tests/core/probe-test.lisp` (nothing is refused any more), `tests/window/access-support.lisp` (`settle`).

Every other file under `tests/` that exists is sealed as it is.

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library. `src/core/` names nothing native and no platform but `:apple`.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`.
- **One named `lisp-image` connection per step**, its name starting `ui6-5e2b-`. **No suite inside it**: a suite in the image has hung the shared server. Single cases only. Disconnect before you return and check that the process is gone. Never stop the shared MCP server.
- **The person's desktop.** Nothing takes the focus from their window, shows a window that activates, sends keys or pointer events, or starts a screen reader. A tray icon and a UI Automation client are on a private desktop only.
- **Tests are sealed.** A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` in `src/`. No text of a secret, a field, a path or a drop in any condition, warning, log or printed object.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
