# ui-backend-impeller

A [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself. It is built in two parts:

- `ui-backend-impeller` (package of the same name): SDL3 windows drawn with Impeller. It opens them, waits for events, draws the pictures and reads them back.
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

On macOS Cmd+Q, Quit in the menu and the logout ask every window that shows to close, as its close button does: the program hears `:on-close` and decides. When no window that shows has an `:on-close`, nobody can answer and the run ends, and so it does while no window shows. On Windows and Linux SDL's quit event is ignored.

## Options

`make-impeller-backend` opens nothing. Its keywords:

| Keyword | Meaning |
|---------|---------|
| `:windows` | `:one` (the default): one window of the system, which shows one window node at a time. `:all`: a window for each window node that is visible |
| `:visible` | `T` by default. `NIL` keeps every window hidden for good and shows no tray icon; frames and captures work as usual |
| `:width` `:height` | the window's size in units. `NIL`: what the window node says, else what its content needs |
| `:scheme` | `:system` (the default) follows the system's light or dark setting; `:light`, `:dark` |
| `:theme` | a canvas-protocol theme |
| `:images` | a function from an asset name to an image source, for icons, pictures and the tray |
| `:rules` | the input rules, by default `ui-backend-rendered:rendered-rules` |
| `:frame-hook` | a function of the run, called on the UI thread after each frame. It may call `ui-capture`, for example to record a video |

A wrong value is a `type-error`.

The window takes `:title`, `:width`, `:height`, `:min-width`, `:min-height` and `:resizable` from the window node that is shown, and follows them. When a person has given the window another size, that size stays until the program sets `:width` or `:height` to a new value. This also holds for a size given to `make-impeller-backend`. A `:width` below the window's own `:min-width` is held to that minimum, and the program gets a `:resize` with the size the window has; the same goes for the height.

Other functions: `impeller-frame-statistics` (frames drawn, wakes, and the last and the worst time of update, draw and swap in milliseconds), `impeller-backend-resources` (how many native things are alive), `impeller-window` (the `SDL_Window` pointer; with a key path that of its window, or `NIL`), `impeller-trays` (the trays of cl-stack-sdl3 that show), `impeller-event` (an SDL event as an event of the core). `ui-capture` answers an `image-protocol` image, also for a hidden or a minimised window.

With vertical sync on, a driver may wait for the display in the first drawing call of the next frame and not in the swap. Under a constant stream of frames that wait is then counted as draw time.

## Windows, trays and drops

- **`:windows :all`:** a window opens when its node comes and closes when the node goes or is hidden. Each has its own size, picture, focus and accessibility tree. While no window node shows, one hidden window is kept for the graphics. F6 raises the next window, a minimised one too; an agent that moves the focus raises none. `ui-capture` takes the window of the first key.
- **A `tray` node** is an icon of the system with a menu. The icon comes from `:images`; without one it is a filled square in the theme's accent colour. A program with an `:on-click` on the tray gets it from a first entry in the menu, named by the tooltip or the title of the first window, because SDL tells of no click on the icon itself. A change is made in the icon and the menu that are there; the menu is built anew only when entries come, go, move or change their kind. On a desktop that shows no tray the program goes on without it and is told once with `ui-backend-warn`. On Linux SDL needs GTK 3 and an AppIndicator library for a tray.
- **Files and text dropped** on a window arrive with the last piece of the drop, as one event at its place: `:on-drop` for files, and a text goes into the field below it or to `:on-drop-text`. Several texts of one drop are joined with line breaks.

## Text

`text-input`, `textarea`, `number-input`, `combobox` and the path of a `file-chooser` take typed text. A `date-input` shows, selects and steps only.

| Keys | What they do |
|---|---|
| ArrowLeft, ArrowRight | One character on screen, also where Hebrew or Arabic stands in the line. With Ctrl a word |
| Home, End; Ctrl+Home, Ctrl+End | The line on screen; the text |
| ArrowUp, ArrowDown, PageUp, PageDown | Lines of a `textarea` |
| Shift with any of these | Selects. So do a drag, Shift and a click, a double click (words) and a triple click (a line) |
| Backspace, Delete; with Ctrl | A character; a word |
| Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+A | Cut, copy, paste, select all. Shift+Delete, Ctrl+Insert and Shift+Insert work too |
| Ctrl+Z; Ctrl+Y, Ctrl+Shift+Z | Undo; redo. Up to 100 edits a field |

- A program hears of an edit with `:change`, a `combobox` with `:search`. What it sets as its answer belongs to that edit, and one undo takes back both. Any other text it sets is an edit of its own. Choosing an option of a `combobox` is an edit too: undo shows the text from before and searches for it, redo chooses the option again (`:change` with its key). Without `:free` the program's value stays the chosen one after such an undo, as when a person types over a choice.
- What an input method composes shows underlined in the field, at the caret, and is no part of its value before it is entered. A window that closes enters it first. The list of candidates is the system's own window, which opens at the caret.
- What is typed into a `combobox` shows also when its program gives no `:text`.
- The path typed into a `file-chooser` is its own until it is chosen. After that a new `:directory` of the program shows.
- The window takes text only while a field that takes some has the focus. The input method is told whether that is a password, a number or a text.
- SDL's hint `SDL_IME_IMPLEMENTED_UI` is set to `composition` when the window opens. The environment variable of that name wins; without `composition` in it the input method draws the composition itself.
- A secret field has no undo, is one word for Ctrl and a double click, and does not give its text to the clipboard.

## Secrets

A node marked `:a11y (:secret t)`, and every node below it, shows bullets for its text.

- **`ui-capture` is an agent's read** and hides what `ui-tree` hides: every text of a secret node is eight bullets, names, headers, options, hints and errors too. Only the caption of a field that is marked itself stays, as in the tree. One entry stands for all options of a select or a radio group, all tabs, pairs, table rows and columns, or buttons of an alert. A chart, a picture and an icon are an empty frame or bullets, and nothing shows what is chosen or where a slider stands. A capture with a secret in it is laid out for itself, so that no size and no place tells a length: it may differ from the screen. The core gives that picture for `(rendered-draw-list run nil t)`, and a node's place in it for `(rendered-visible-rectangle run key-path t)`.
- **What only shows a text** has eight bullets on screen, whatever the length: `text`, `heading`, `link`, `badge`, `code-block`, an alert's text, the values of a `kv-list`, the cells of a `table`, an `option` or `tree-item`, the caption of a `progress`, the text in place of an `icon` or `image`, and the tooltip of any secret node. The bar of a secret `progress` is drawn as one with no value.
- **A field** (`text-input`, `textarea`, `number-input`, `date-input`, `select-input`, `combobox`, `file-chooser`) has one bullet a character on screen, for the person who types. A capture has eight, also when the field is empty, and no caret, selection or scroll position.
- Nothing is copied or cut out of a secret field, and it has no undo. A field whose mark comes or goes, its own or that of a node above it, forgets what it kept: its edits, what is being composed, a typed text or path the program does not have, and where its caret was. The caret starts at the beginning.
- **Not masked on screen,** for the person at the window: names (a field's label, titles, table headers, the keys of a `kv-list`, the labels of buttons and menu items), hints and errors, the options in the open list of a secret `select-input` or `combobox`, a `chart`, a picture itself, and where a secret `slider`, `checkbox`, `switch` or `radio-group` stands.
- **Not masked in a capture:** key paths are public, and how many children, options of a `listbox` or items of a `tree` there are, as in `ui-tree`. `rendered-snapshot`, `rendered-rectangle` and `rendered-draw-list` without its last argument are the program's own view and have the values or the sizes.

## Accessibility

Each window gives its accessibility tree to the system through [cl-stack-accesskit](https://github.com/egao1980/cl-stack-accesskit), so a screen reader or another assistive client can read it and act on it. There is nothing to switch on.

| Platform | What a client gets |
|---|---|
| Windows x86-64 | the tree, by UI Automation |
| Linux x86-64 | the tree, by AT-SPI. Run on a private accessibility bus that says a client is there; no real client has read it |
| macOS arm64 | nothing in the published package, which has no library for macOS. With a library built from a checkout of cl-stack-accesskit it is meant to give the tree; that has not been run |
| Anywhere else | nothing: AccessKit has nothing for it |

Where a client gets nothing the window works as ever, `:state` is `:unsupported`, and there is no warning. On Linux x86-64 and on Windows a library that is missing is a failure and is told.

- **What a client reads:** the names, roles, states, values and places of the widgets, the text of a field by character, word and line, the caret and the focus. It reads any label in full; agent access (`:agent-access`) does not limit it, for it serves the person at the screen.
- **What it does:** it presses, toggles, chooses, opens, closes, scrolls into view, sets a text or a number and selects text. The program gets the ordinary events (`:click`, `:change`). A request is performed in the next turn, in order. One for the window itself is refused when another window shows by then. A read-only field keeps its value. At most 1,000 wait; more are dropped.
- **What it costs:** nothing is made before a client asks. After that a turn that changed something sends one update.
- **Passwords:** a client can set a secret field but reads neither its text nor its length.

`(impeller-accessibility-statistics backend)`, from any thread, answers a plist. The counts go on over a stop.

| Key | Value |
|---|---|
| `:state` | `:closed`; `:unsupported`, no adapter for this platform or, on macOS, no library; `:failed`, it could not be made; `:waiting`, nobody asked yet; `:active`, a client has the tree. With several windows the best of their states |
| `:trees` `:updates` | how many whole trees and how many updates were given |
| `:requests` `:refused` `:dropped` | how many requests were performed, were refused, and came when the queue was full or still waited at the stop |
| `:error` | the last error, or `NIL` |

An error of accessibility does not stop the program. It is kept in `:error`, and the first one of a session is told once with `ui-backend-warn`: a `ui-backend-warning` in the next batch of the run. Its text is fixed, says whether the tree or a request was lost, and has the type of the error but no text of the window. It does no harm when it cannot be written. After a failed update the client keeps what it had, and the next turn that does something tries again with the whole tree.

Limits: nobody has tried it with Narrator, NVDA or JAWS yet. A window that is not in front has no focused element for a client. Windows brings a window to the front before a client acts on it. A client can turn that off (`AutoSetFocus`), but a window has come to the front with it off too; the cause is not known. On Windows and macOS a client that has gone is not noticed, so the state stays `:active`. Under Wayland a client is not told where on the screen a window is. A window whose nodes are nested deeper than 200 levels is not told: a client keeps the last tree until the window is less deep again.

What AccessKit 0.24.0 does not tell a client of UI Automation, though the tree has it: that a field is invalid (its error text is the description), that something is out of view (`IsOffscreen`), the heading level as such, the columns and headers of a table as a grid, the chosen button of a radio group as its selection. The text of a `textarea` can be read and selected but not set. A number field without bounds reads as 0 to 0; setting it works. Toggling a read-only checkbox and opening a read-only select answer success and do nothing.

Other limits: an option that is chosen but scrolled out of view is not in the tree.

### The tree as data

The core gives the tree as data and takes what a client asks as data. The names are AccessKit's, as keywords; `(rendered-accessibility-words)` has the tables. `impeller-accessibility-data` and `impeller-accessibility-request` translate both for `cl-stack-accesskit`.

| Call, on the UI thread | What it gives |
|---|---|
| `(rendered-accessibility-tree run)` | `(:token T :root ID :focus ID :nodes ((ID ROLE PROPERTIES CHILDREN)…))`, places in physical pixels |
| `(rendered-accessibility-update run token)` | what is new since that token, in the same form, or `NIL` |
| `(rendered-accessibility-act run '(:action :click :target ID))` | `(:done EVENT…)` or `(:refused REASON)` |
| `(rendered-text-lines run key-path)` | the lines of a text field with the place of each character |

`host-accessibility-changed` tells a host that there may be something new, once until it asks again. A run that nobody asked makes no node.

- A request does what the person's own hand would do: the same rules, the same events, `:user` as their origin, and one undo step for a text. Setting a selection or a value does not move the focus.
- One difference to the pointer: a person's first click elsewhere only closes an open list of options or a popover with `:dismiss :any`. A client's `:click` does what it names at once and leaves those open. Behind an open menu a client is refused with `:not-now`, as a person's click there only closes the menu.
- What an input method composes is entered before a request is done, as a press of the pointer enters it. Only scrolling the field itself leaves it.
- While a dialog, an alert or a file chooser shows, the tree has only that, with its popovers, and a menu of the bar that is open over it.
- A list, a tree, a table and a block of code have the rows in view and one more at each edge. A text field has all its text and the places of what is in view.
- An item of a tree is below the item it is in, and its place is counted among those beside it. The items that hold one in view are there too, also when they are scrolled away.
- A secret field gives its role, its caption and its flags, and takes a new text. Any other secret has eight bullets for its name, also when it has no name or an empty text, and tells no value, state, position or count. A name the program writes itself, `:a11y (:label ...)`, is public and is told, as in `ui-tree`. So a client hears neither whether a secret box is checked nor which secret option is chosen.
- A row of a table that can be chosen is a toggle for a client of UI Automation, on when it is chosen: AccessKit gives such a client no selection of rows. Toggling the chosen row leaves it chosen where one is chosen at a time.
- A client cannot extend a selection of several rows (a click takes one row), activate a row, type a date, or walk through a label character by character. A row of a table is named by the texts of its cells ("Ada, 36"; a cell with no text gives nothing) and goes by its place: after sorting the nodes stay and the texts move. In a table with `:row-key` it goes by its record: the nodes move with their texts, and so do the cursor and the start of a selection.

## Threads

- The thread that calls `run-ui` is the UI thread. Every call into SDL, Impeller and what is below it is made there. On macOS it has to be the main thread.
- `ui-send`, `ui-act`, `ui-tree`, `ui-capture` and `ui-stop` work from any other thread, also while the window sleeps. They wake it.
- An idle window sleeps in SDL's wait. Nothing is polled.
- Float traps are masked while the backend works. Your own code gets its traps back after each call.

## Errors

- What cannot be opened is a `ui-backend-error` with the operation `backend-start` and the library's error as its cause. Everything that was open is closed by then.
- A frame that cannot be drawn, or a hook that fails, is a `ui-backend-error` with the operation `:frame`. The restart `continue` leaves the frame out, `abort-run` ends the run.
- On macOS a window that is out of sight may have nothing to draw on. Its frame stays owed and is tried again within a tenth of a second.
- After `backend-stop` under a run that is still live, the window and its fonts are gone. A commit that has to measure text is then a `ui-backend-error`. End the run with `ui-stop` instead.

## What it needs

- Windows and Linux: an OpenGL ES 3.0 driver, on Linux through EGL (`SDL_VIDEO_FORCE_EGL` is set to `1` before SDL opens). None is bundled. macOS: Metal.
- The native libraries of [cl-stack-sdl3](https://github.com/egao1980/cl-stack-sdl3) and [cl-stack-impeller](https://github.com/egao1980/cl-stack-impeller). They come with those packages, as does the library of cl-stack-accesskit on Windows.
- SBCL. The suites run on Windows 11 x86-64, on Linux x86-64 and arm64 under virtual X11 and Wayland displays with Mesa's software driver, and on macOS arm64.

## Changes

**0.4.1**

- `action-p` gives `find-method` class objects, so a backend can be made on Miser (#25). The core takes ICU there, from cl-stack-unicode 0.1.3.

**0.4.0**

- macOS (Metal) and Linux (OpenGL ES through EGL, X11 and Wayland) beside Windows.
- `:windows :all` for several windows at a time, the `tray` node, files and text dropped from the desktop.
- The core accepts `drawing-view`, `ui-layout:constrained` and `tray`, and takes a Mac's keys.
- The items of an open tree item are below it in the accessibility tree and are counted in their own group (#15). A row of a table with `:row-key` is its record there.
- For existing programs: the window stays one with `:windows :one`, the default. A program that has a `tray` node now gets an icon, where the node was refused before. A drop asks the program's rules with its source. A failure of accessibility is told once with `ui-backend-warn`. ui-protocol 0.23.0, ui-layout 0.4.0, cl-stack-sdl3 3.4.22.4, cl-stack-impeller 1.4.0.3 and canvas-backend-impeller 0.2.0 are the least versions.

## Not there yet

- Typing a date, completion and spelling. Input methods are tested with SDL's events, not yet by a person with a real one.
- A lost OpenGL context is not made again: the frame fails and a new run has to be started.

## The core alone

`(ui-backend-rendered:make-rendered-backend :width 800 :height 600)` is a backend for `make-ui-run`, `rendered-draw-list` answers the picture of the run and `rendered-input` takes the events of a window.

What a host can do beyond one window it says in `host-capabilities`. The window above does all of these, several windows with `:windows :all`.

- **`:windows`: several windows at a time.** Each visible window node then has its own picture, size, scale, focus, offsets and accessibility tree. `(with-rendered-window (run '("two")) …)` says which window every `rendered-` function in its body means, `rendered-input` too; for a window that is not shown the body does not run and the value is `NIL`. Outside of it the active window is meant, the last that got `(:window-focus :focused t)`. `rendered-windows` lists the windows. A call of the host about a window is made inside that window. F6 asks for the next one with `host-activate-window`. A program has one display, so a view that chooses by the width of the display goes by the active window. A window that is hidden and shown again has its focus, its offsets and its size again.
- **`:tray`: trays as data.** `rendered-trays` says what to show and `host-trays-changed` that it is another now. `(:tray :key-path PATH)` is a choice in one.
- **Drops from outside** come as `(:drop-files :x X :y Y :paths PATHS)` and `(:drop-text :x X :y Y :text TEXT)`. A text on a field that can be edited is typed there. Anywhere else the window gets it with `:on-drop-text`.
- **Limits:** one `constrained` without a solution stops the layout of its window. A drawing that is disabled or hidden while a button is down on it is not told that the press ended: the core sends the `:leave`, and ui-protocol gives no event to such a node ([ui-protocol#119](https://github.com/egao1980/ui-protocol/issues/119)).
- With the `host-platform` `:apple` the text fields and the lists take a Mac's keys.

The contracts are "UI3 contract, the core", "UI3 contract, the window", "UI4 contract (text input)", "UI5 contract, the core" and "UI5 contract, the window (AccessKit on Windows)" in [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md) ([cl-stack#1238](https://github.com/egao1980/cl-stack/issues/1238)).

## Tests

```sh
cl-repo test --system ui-backend-impeller/tests        # the window; needs a desktop and OpenGL ES 3.0
cl-repo test --system ui-backend-impeller/core/tests   # the core; no window and no GPU
```

The window's tests keep their windows hidden. On macOS and Linux the cases that show a window or a tray icon run only where the environment variable `CL_STACK_UI_MAY_SHOW` is `1`. On Windows they run on a private desktop, see below. `CL_STACK_UI_MEASURE=1` prints frame times. `.github/workflows/platforms.yml`, started by hand, runs the suite on macOS and Linux. On Linux x86-64 it also runs `ui-backend-impeller/bus-tests`, one case with an accessibility bus and one without, each in its own process; they belong on a private D-Bus session, never on a person's.

One case writes to the clipboard and puts back what was there. It runs only where `CL_STACK_UI_MAY_USE_CLIPBOARD` is `1`, which belongs on a machine where nobody has copied anything: on macOS and Linux only text comes back, and on Windows what the case writes may stay in the clipboard history.

On Windows the cases with a UI Automation client run on a private desktop, because such a client can take the focus from the person at the machine, even with `AutoSetFocus` off. They are the system `ui-backend-impeller/client-tests`, with the cases that show a window or a tray icon. One case of the window's suite starts a second Lisp on a new private desktop (`cl-stack-accesskit/desktop`), which loads and runs them. It passes when all of them passed, and says how many ran. The suite watches the desktop it was started from: if a window of that run comes to the front there, the run is ended and the case fails. Anywhere else these cases and `tests/window/uia-client.ps1` refuse to start, in a REPL too. They need PowerShell 7 (`pwsh`).

## Licence

MIT.
