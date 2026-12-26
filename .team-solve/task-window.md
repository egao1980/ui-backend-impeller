---
system: ui-backend-impeller
test-system: ui-backend-impeller/tests
brief: ../lane-cl-stack-window-ui-impeller-ui3-9b4f/docs/capabilities/ui.md
---

# ui-backend-impeller: the SDL3 and Impeller window of the self-drawn ui backend (slice UI3, run B, cl-stack#1238)

Implement the section "UI3 contract, the window (`ui-backend-impeller`)" of the brief (`docs/capabilities/ui.md` of cl-stack). Read the whole section, and for its background "UI3 contract, the core (`ui-backend-rendered`)" and "Self-drawn backend on Impeller (UI)". The sealed tests are in `tests/window/`. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## Before the start

The names under "What cl-stack-sdl3 must have" and "What the core must have" exist: they are built first, by the coordinator. If one is missing, stop that part and say so in `notes.md`. Do not reach into the core or into cl-stack-sdl3 instead.

## What to build

1. **The API of the brief**, exported from the one package `ui-backend-impeller`. `src/window/package.lisp` exports every name already: add no export without a reason written to `notes.md`. **`src/window/stubs.lisp` is replaced**: delete it and its line in the `.asd`, add your own files under `src/window/`. A docstring on every export.
2. **`impeller-event` first.** It needs no window, and `event-test` passes with it alone.
3. **Then the session** (open, close, resources), the loop, frames, the window's props, capture, live resize, failures, in this order. Close in the order the brief gives.
4. The README's text on this system and on how to run its tests.

Not in this run (do not build): text editing, input methods, files dropped from the desktop, a tray, more than one OS window, accessibility, a look, layout or input rule of its own, the demo, the release version (it stays `0.0.1`).

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots; the core counts as another system. The exports of `cl-stack-sdl3.ffi` and `cl-stack-impeller.ffi` are public. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library. `ui-backend-impeller/core` must still load and pass its tests with no native library: do not touch `src/core/` or `tests/core/`.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`, with per call `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. The whole suite: `cl-repo.cmd test --system ui-backend-impeller`, in a fresh process.
- **One named `lisp-image` connection per step**, its name starting `ui3-9b4f-`. Source registry: this checkout first, then the newest version directory of each system under `C:\Users\egao1\.local\share\cl-repository\systems\`. No full suite inside it. A native fault ends the image: spawn a new one, and try what may fault in a child process. Abort every debugger level at once. Kill the image before you return and check that it is gone. Never stop the shared MCP server.
- **The person's desktop.** Keep windows hidden; only the sealed test shows one, without the focus. Never restore a shown window: it takes the focus. Put the clipboard's text back, and leave a clipboard alone that holds something else.
- **Tests are sealed.** Do not edit `tests/window/`, `tests/core/`, this file or the brief. A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files under `tests/window/`, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` in `src/`, and no catch-all handler but where the brief turns an error into `ui:ui-backend-error` or keeps it from crossing C.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
