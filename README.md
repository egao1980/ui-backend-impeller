# ui-backend-impeller

A [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself. It is built in two parts:

- `ui-backend-impeller/core` (package `ui-backend-rendered`): a ui run to a [canvas-protocol](https://github.com/egao1980/canvas-protocol) draw list, and pointer and key events to the program's events. It has no window and loads no graphics library.
- `ui-backend-impeller`: an SDL3 window drawn with Impeller. Not written yet; the system loads the core.

The core works on its own: `(make-rendered-backend :width 800 :height 600)` is a backend for `ui:make-ui-run`, `rendered-draw-list` answers the picture of the run and `rendered-input` takes the events of a window. Typing text comes with the window. The contract is "UI3 contract, the core" in [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md) ([cl-stack#1238](https://github.com/egao1980/cl-stack/issues/1238)).

## Tests

`(asdf:test-system "ui-backend-impeller")`. No window and no GPU needed.

## Licence

MIT.
