---
system: ui-backend-impeller/core
test-system: ui-backend-impeller/core/tests
brief: ../lane-cl-stack-ui-impeller-ui3-9b4f/docs/capabilities/ui.md
---

# ui-backend-impeller/core: the native-free core of the self-drawn ui backend (slice UI3, run A, cl-stack#1238)

Implement the section "UI3 contract, the core (`ui-backend-rendered`)" of the brief (`docs/capabilities/ui.md` of cl-stack). Read the whole section, and for its background "Self-drawn backend on Impeller (UI)" and "The look and the core's home". The sealed tests are in `tests/core/`. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## What to build

1. **The API of the brief**, exported from the one package `ui-backend-rendered`. `src/core/package.lisp` exports every name already: add no export without a reason written to `notes.md`. **`src/core/stubs.lisp` is replaced**: delete it and its line in the `.asd`, add your own files under `src/core/`. A docstring on every export.
2. **`src/core/rules.lisp` and `src/core/vocabulary.lisp` are specification.** Keep them. A rule that is wrong is reported in `notes.md`, not changed silently.
3. **One widget** first: `draw-context`, `widget-theme`, `widget-size`, `widget-parts`, `draw-widget`. They need no run. `draw-test` and most of `theme-test` pass with them alone.
4. **Geometry** with ui-layout: one tree a window, updated in place. **Then the backend**: the native tree, commits, focus, surfaces, input through the rule program, scrolling, clocks, agent access, the host.
5. The answers of `canvas:component-style` are kept per theme, a node's picture per its inputs; `rendered-counts` counts honestly.
6. Dates and typed numbers go into `src/core/values.lisp`, which names nothing of canvas-protocol.

Not in this run (do not build): a window, an event loop, capture, text editing, composition, anything native, a demo, the release version (it stays `0.0.1`).

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`, with per call `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. The whole suite: `cl-repo.cmd test --system ui-backend-impeller/core`, in a fresh process.
- **One named `lisp-image` connection per step**, its name starting `ui3-9b4f-`. Source registry: this checkout first, then the newest version directory of each system under `C:\Users\egao1\.local\share\cl-repository\systems\`. No full suite inside it. Kill it before you return and check that it is gone. Never stop the shared MCP server.
- **Tests are sealed.** Do not edit `tests/core/`, this file or the brief. A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files under `tests/core/`, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` and no catch-all handler in `src/`.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
