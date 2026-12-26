---
system: ui-backend-impeller
test-system: ui-backend-impeller/tests
brief: ../lane-cl-stack-ui-impeller-ui4-5d3a/docs/capabilities/ui.md
---

# ui-backend-impeller: text input between SDL and the core (slice UI4, the window, cl-stack#1239)

Implement "The window" and "The host" of the section "UI4 contract (text input)" of the brief (`docs/capabilities/ui.md` of cl-stack). Read the whole section, and for its background "UI3 contract, the window (`ui-backend-impeller`)". The sealed tests are in `tests/window/`; the new ones are `text-paragraph-test` and `text-input-test`. Where the brief and a sealed test differ, the test is the contract: follow it and note the difference in the ledger's `notes.md`.

## Before the start

The core of this slice is solved and green (`task.md`). cl-stack-sdl3 3.4.22.2 has the text-input functions and the events `:text-editing` and `:text-editing-candidates`; its README describes them and SDL's order of events. If one is missing, stop that part and say so in `notes.md`.

## What to build

1. **`impeller-event`** for the two new events. It needs no window.
2. **The host's methods**: `core:host-set-text-input`, `core:host-cancel-composition`, `core:host-place-input-method`.
3. **The session**: the hint before text input first starts, text input off at the start, stopped before the window is destroyed on every way out. The call that turned it on in `open-session` goes away.
4. `text-paragraph-test` runs the core alone on the real measurer. A case that fails there is a fault of the core, or of the measurer: say which in `notes.md`, with a minimal reproduction.
5. The README's text on text input: what works, and that the composition is drawn in the field and the candidates by the system.

There is no stub file for the window; the package exports nothing new.

Not in this run (do not build): anything in the core but a fault that 4 finds, and that only with the coordinator's word; drawing candidates; choosing or changing an input language; accessibility; drag and drop; the demo; the release version (it stays `0.1.0`).

## Rules for every step

- **Lisp source (`.lisp`, `.asd`) is read and edited only through the `lisp-code` MCP tools**, paths relative to `D:\work\cl-workspace`. Other files use the ordinary tools.
- **Public API only, tests included.** No `pkg::internal`, no `find-symbol`, no reading another system's slots; the core counts as another system. The exports of `cl-stack-sdl3.ffi` are public. A gap in another library goes to `notes.md` with a minimal reproduction; do not work around it and do not write in other repositories.
- **Dependencies** are those in the `.asd`. No other system, no third-party library.
- **Every shell command through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …`**, PowerShell only. `cl-repo` is `cl-repo.cmd`, with per call `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. The whole suite: `cl-repo.cmd test --system ui-backend-impeller`, in a fresh process.
- **One named `lisp-image` connection per step**, its name starting `ui4-5d3a-`. Source registry: this checkout first, then the newest version directory of each system under `C:\Users\egao1\.local\share\cl-repository\systems\`. No full suite inside it. Kill the image before you return and check that it is gone. Never stop the shared MCP server.
- **The person's desktop.** Windows stay hidden. Nothing takes the focus, sends keys to the system, changes the input language, a keyboard layout or a setting of Windows, or installs an input method. Events go into the test's own SDL queue. The real clipboard only through `call-with-clipboard`; never print what it held.
- **Tests are sealed.** Do not edit any file under `tests/` that exists now, the two task files or the brief. A sealed test you believe cannot pass: stop that part, write file, case and proposed fix into `notes.md`, and say so. Tests of your own go into new files under `tests/window/`, listed after the sealed ones.
- **Conditions per CLHS 9**: no `ignore-errors` in `src/`, and no catch-all handler but where the brief of UI3 has one.
- **No downloads and no installs**; `cl-repo.cmd test` fetching the stack's published packages is the one exception.
- **The ledger is outside the repository**: the directory named on the "Ledger:" line of the step's task text.
- **Do not commit, push, seal or open PRs** unless the step says so. Nothing is posted anywhere.
