# ui-backend-impeller

A [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself. It is built in two parts:

- `ui-backend-impeller` (package of the same name): an SDL3 window drawn with Impeller. It opens the window, waits for events, draws the picture and reads it back.
- `ui-backend-impeller/core` (package `ui-backend-rendered`): the widgets, the layout and the input rules. It turns a ui run into a [canvas-protocol](https://github.com/egao1980/canvas-protocol) draw list, and pointer and key events into the program's events. It has no window and loads no graphics library.

## Run a program in a window

```lisp
(asdf:load-system "ui-backend-impeller")

(defclass counter () ())
(defmethod stack-ui:ui-init ((program counter)) 0)
(defmethod stack-ui:ui-update ((program counter) model message)
  (if (eq message :more) (1+ model) model))
(defmethod stack-ui:ui-view ((program counter) model)
  (stack-ui:window (list (stack-ui:text (format nil "~D" model) :key "count")
                         (stack-ui:button "More" :key "more" :on-click :more))
                   :key "main" :title "Counter" :width 320 :height 200))

(stack-ui:run-ui (make-instance 'counter)
                 :backend (ui-backend-impeller:make-impeller-backend))
```

`run-ui` returns the model when the program quits, when `ui-stop` is called from any thread, or when the window is closed and the window node has no `:on-close`. A backend can be used again after that. Only one backend may be open in a process at a time: stopping one closes SDL for the other.

## Options

`make-impeller-backend` opens nothing. Its keywords:

| Keyword | Meaning |
|---------|---------|
| `:visible` | `T` by default. `NIL` keeps the window hidden for good; frames and captures work as usual |
| `:width` `:height` | the window's size in units. `NIL`: what the window node says, else what its content needs |
| `:scheme` | `:system` (the default) follows the system's light or dark setting; `:light`, `:dark` |
| `:theme` | a canvas-protocol theme |
| `:images` | a function from an asset name to an image source |
| `:rules` | the input rules, by default `ui-backend-rendered:rendered-rules` |
| `:frame-hook` | a function of the run, called on the UI thread after each frame. It may call `ui-capture`, for example to record a video |

A wrong value is a `type-error`.

The window takes `:title`, `:width`, `:height`, `:min-width`, `:min-height` and `:resizable` from the window node that is shown, and follows them. When a person has given the window another size, that size stays until the program sets `:width` or `:height` to a new value. This also holds for a size given to `make-impeller-backend`. A `:width` below the window's own `:min-width` is held to that minimum, and the program gets a `:resize` with the size the window has; the same goes for the height.

Other functions: `impeller-frame-statistics` (frames drawn, wakes, and the last and the worst time of update, draw and swap in milliseconds), `impeller-backend-resources` (how many native things are alive), `impeller-window` (the `SDL_Window` pointer), `impeller-event` (an SDL event as an event of the core). `ui-capture` answers an `image-protocol` image, also for a hidden or a minimised window.

With vertical sync on, a driver may wait for the display in the first drawing call of the next frame and not in the swap. Under a constant stream of frames that wait is then counted as draw time.

## Secrets

A node marked `:a11y (:secret t)`, and every node below it, shows bullets for its text.

- **`ui-capture` is an agent's read** and hides what `ui-tree` hides: every text of a secret node is eight bullets, names, headers, options, hints and errors too. Only the caption of a field that is marked itself stays, as in the tree. One entry stands for all options of a select or a radio group, all tabs, pairs, table rows and columns, or buttons of an alert. A chart, a picture and an icon are an empty frame or bullets, and nothing shows what is chosen or where a slider stands. A capture with a secret in it is laid out for itself, so that no size and no place tells a length: it may differ from the screen. The core gives that picture for `(rendered-draw-list run nil t)`, and a node's place in it for `(rendered-visible-rectangle run key-path t)`.
- **What only shows a text** has eight bullets on screen, whatever the length: `text`, `heading`, `link`, `badge`, `code-block`, an alert's text, the values of a `kv-list`, the cells of a `table`, an `option` or `tree-item`, the caption of a `progress`, the text in place of an `icon` or `image`, and the tooltip of any secret node. The bar of a secret `progress` is drawn as one with no value.
- **A field** (`text-input`, `textarea`, `number-input`, `date-input`, `select-input`, `combobox`, `file-chooser`) has one bullet a character on screen, for the person who types. A capture has eight, also when the field is empty, and no caret, selection or scroll position.
- Ctrl+C copies nothing from a secret field.
- **Not masked on screen,** for the person at the window: names (a field's label, titles, table headers, the keys of a `kv-list`, the labels of buttons and menu items), hints and errors, the options in the open list of a secret `select-input` or `combobox`, a `chart`, a picture itself, and where a secret `slider`, `checkbox`, `switch` or `radio-group` stands.
- **Not masked in a capture:** key paths are public, and how many children, options of a `listbox` or items of a `tree` there are, as in `ui-tree`. `rendered-snapshot`, `rendered-rectangle` and `rendered-draw-list` without its last argument are the program's own view and have the values or the sizes.

## Threads

- The thread that calls `run-ui` is the UI thread. Every call into SDL, OpenGL and Impeller is made there. On macOS it has to be the main thread.
- `ui-send`, `ui-act`, `ui-tree`, `ui-capture` and `ui-stop` work from any other thread, also while the window sleeps. They wake it.
- An idle window sleeps in SDL's wait. Nothing is polled.
- Float traps are masked while the backend works. Your own code gets its traps back after each call.

## Errors

- What cannot be opened is a `ui-backend-error` with the operation `backend-start` and the library's error as its cause. Everything that was open is closed by then.
- A frame that cannot be drawn, or a hook that fails, is a `ui-backend-error` with the operation `:frame`. The restart `continue` leaves the frame out, `abort-run` ends the run.
- After `backend-stop` under a run that is still live, the window and its fonts are gone. A commit that has to measure text is then a `ui-backend-error`. End the run with `ui-stop` instead.

## What it needs

- An OpenGL ES 3.0 driver. None is bundled.
- The native libraries of [cl-stack-sdl3](https://github.com/egao1980/cl-stack-sdl3) and [cl-stack-impeller](https://github.com/egao1980/cl-stack-impeller). They come with those packages.
- It was built and run on Windows 11 x86-64 with SBCL. macOS and Linux have not been run.

## Not there yet

- Text input. Text fields show their value, the caret and the selection, but typing does nothing. It comes with slice UI4, with the place of an input method's window.
- Files dropped from the desktop, a tray icon, more than one window of the system at a time (F6 goes to the next window node), accessibility for screen readers.
- A lost OpenGL context is not made again: the frame fails and a new run has to be started.

## The core alone

`(ui-backend-rendered:make-rendered-backend :width 800 :height 600)` is a backend for `make-ui-run`, `rendered-draw-list` answers the picture of the run and `rendered-input` takes the events of a window.

The contracts are "UI3 contract, the core" and "UI3 contract, the window" in [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md) ([cl-stack#1238](https://github.com/egao1980/cl-stack/issues/1238)).

## Tests

```sh
cl-repo test --system ui-backend-impeller/tests        # the window; needs a desktop and OpenGL ES 3.0
cl-repo test --system ui-backend-impeller/core/tests   # the core; no window and no GPU
```

The window's tests keep their windows hidden, except one case that shows a window without giving it the focus. One case writes to the clipboard and puts back what was there; when it cannot, it is reported as skipped.

## Licence

MIT.
