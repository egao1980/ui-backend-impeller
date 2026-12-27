(defsystem "ui-backend-impeller"
  :version "0.4.0"
  :description "A ui-protocol backend that draws every widget itself: the native-free core in an SDL3 window drawn with Impeller"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; The window (cl-stack#1238, run B). The core below loads and tests with no native library.
  :depends-on ("ui-backend-impeller/core"
               (:version "canvas-backend-impeller" "0.2.0")
               (:version "cl-stack-impeller" "1.4.0.3")
               (:version "cl-stack-sdl3" "3.4.22.4")
               ;; its library is there on Windows and Linux x86-64; without one the window has no
               ;; accessibility. :OS-WINDOWS is UIOP's and stands before any system is loaded
               (:feature (:or :os-macosx :linux (:and :os-windows :x86-64))
                         (:version "cl-stack-accesskit" "0.24.0.1"))
               "cffi"
               (:version "image-protocol" "0.4.0")
               (:version "bordeaux-threads" "0.9.4"))
  :pathname "src/window"
  :serial t
  :components ((:file "package")
               (:file "event")
               (:file "accessibility")
               (:file "adapter")
               (:file "backend")
               (:file "graphics")
               (:file "host")
               (:file "session")
               (:file "bridge")
               (:file "window")
               (:file "drops")
               (:file "tray")
               (:file "frame")
               (:file "capture")
               (:file "loop"))
  :in-order-to ((test-op (test-op "ui-backend-impeller/tests"))))

(defsystem "ui-backend-impeller/tests"
  :depends-on ("ui-backend-impeller"
               "ui-protocol/headless"
               "ui-protocol/gallery"
               ;; the tests read SDL's own state and queue events through cl-stack-sdl3.ffi
               "cffi"
               (:feature (:or :os-macosx :linux (:and :os-windows :x86-64))
                         (:version "cl-stack-accesskit" "0.24.0.1"))
               (:feature (:and :os-windows :x86-64) "cl-stack-accesskit/desktop")
               (:version "bordeaux-threads" "0.9.4")
               (:version "rove" "0.15.1")
               (:version "rove-fixtures" "0.1.2"))
  :pathname "tests/window"
  :serial t
  :components ((:file "package")
               (:file "support")
               (:file "event-test")
               (:file "window-test")
               (:file "frame-test")
               (:file "capture-test")
               (:file "loop-test")
               (:file "failure-test")
               (:file "teardown-test")
               (:file "session-test")
               (:file "secret-picture-test")
               (:file "text-support")
               (:file "text-paragraph-test")
               (:file "text-input-test")
               (:file "text-input-end-test")
               (:file "ui6-windows-test")
               (:file "ui6-drop-test")
               (:file "ui6-platform-test")
               (:file "ui6-tray-test")
               ;; on Windows in ui-backend-impeller/client-tests, on a private desktop
               (:file "ui6-tray-shown-test" :if-feature (:not (:and :os-windows :x86-64)))
               (:file "ui6-frame-time-test")
               (:file "ui6-own-window-test")
               (:file "ui6-repair-test")
               (:file "ui6-repair-shown-test" :if-feature (:not (:and :os-windows :x86-64)))
               (:file "shown-window-test" :if-feature (:not (:and :os-windows :x86-64)))
               ;; accessibility, which only Windows has
               (:module "access"
                :pathname ""
                :serial t
                :if-feature (:and :os-windows :x86-64)
                :components ((:file "access-support")
                             (:file "access-words-test")
                             (:file "access-moment-test")
                             (:file "access-end-test")
                             (:file "access-order-test")
                             (:file "access-trouble-test")
                             (:file "ui6-repair-access-test")
                             ;; runs ui-backend-impeller/client-tests
                             (:file "access-desktop-test")))
               (:file "access-elsewhere-test"
                :if-feature (:not (:and :os-windows :x86-64))))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))

;; The cases that use a UI Automation client in a second process. They refuse to run on the desktop of
;; the person at the machine: the suite above loads and runs them in a Lisp on a private one.
(defsystem "ui-backend-impeller/client-tests"
  :depends-on ("ui-backend-impeller/tests")
  :pathname "tests/window"
  :serial t
  :components ((:module "clients"
                :pathname ""
                :serial t
                :if-feature (:and :os-windows :x86-64)
                :components ((:file "client-cases")
                             (:file "access-client-test")
                             (:file "access-moment-client-test")
                             (:file "access-end-client-test")
                             (:file "access-row-client-test")
                             (:file "ui6-tray-shown-test")
                             (:file "ui6-repair-shown-test")
                             (:file "shown-window-test"))))
  :in-order-to ((test-op (test-op "ui-backend-impeller/tests"))))

;; One case a process, on Linux with AccessKit's library: see the file.

(defsystem "ui-backend-impeller/bus-tests"
  :depends-on ("ui-backend-impeller/tests")
  :pathname "tests/window"
  :components ((:file "ui6-linux-access-test" :if-feature :linux))
  :perform (test-op (o c)
                    (unless (symbol-call :ui-backend-impeller/tests :run-bus-case)
                      (error "tests failed for ~A" (component-name c)))))

(defsystem "ui-backend-impeller/core"
  :version "0.4.0"
  :description "Drawn widgets for ui-protocol: node, state and rectangle to a canvas-protocol draw list; layout, rules, focus and input. Opens no window and touches no GPU; its only native library is ICU, through cl-stack-unicode"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; Nothing that opens a window or touches a GPU, here or below: tests/core/closure-test.lisp.
  :depends-on ((:version "ui-protocol" "0.23.0")
               (:version "canvas-protocol" "0.17.0")
               (:version "cl-stack-unicode" "0.1.1")
               ;; brings optimize-protocol and optimize-backend-cassowary
               (:version "ui-layout" "0.4.0")
               (:version "logic-protocol" "0.10.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "bordeaux-threads" "0.9.4"))
  :pathname "src/core"
  :serial t
  :components ((:file "package")
               (:file "rules")
               (:file "vocabulary")
               (:file "accessibility-words")
               ;; texts and values: no node, no run, no drawing
               (:file "values")
               (:file "editing")
               (:file "history")
               ;; one widget: no run, no tree, no window
               (:file "rectangle")
               (:file "context")
               (:file "theme")
               (:file "paint")
               (:file "widget")
               (:file "places")
               (:file "leaves")
               (:file "drawings")
               (:file "bars")
               (:file "fields")
               (:file "controls")
               (:file "containers")
               (:file "rows")
               (:file "table")
               (:file "surfaces")
               (:file "host")
               (:file "native")
               (:file "stage")
               (:file "backend")
               (:file "boxes")
               (:file "geometry")
               (:file "hit")
               (:file "scene")
               (:file "secrets")
               (:file "facts")
               (:file "judge")
               (:file "focus")
               (:file "settle")
               (:file "actions")
               (:file "writer")
               (:file "ranges")
               (:file "row-actions")
               (:file "surface-actions")
               (:file "pointer-actions")
               (:file "drawing-actions")
               (:file "text-actions")
               (:file "input")
               (:file "composition")
               (:file "drops")
               (:file "run")
               (:file "trays")
               (:file "accessibility-text")
               (:file "accessibility-nodes")
               (:file "accessibility-parts")
               (:file "accessibility-runs")
               (:file "accessibility")
               (:file "accessibility-requests")
               (:file "windows"))
  :in-order-to ((test-op (test-op "ui-backend-impeller/core/tests"))))

(defsystem "ui-backend-impeller/core/tests"
  :depends-on ("ui-backend-impeller/core"
               "ui-protocol/headless"
               "ui-protocol/gallery"
               (:version "ui-layout" "0.4.0")
               "ui-layout/gallery"
               (:version "bordeaux-threads" "0.9.4")
               (:version "rove" "0.15.1")
               (:version "rove-fixtures" "0.1.2"))
  :pathname "tests/core"
  :serial t
  :components ((:file "package")
               (:file "support")
               (:file "closure-test")
               (:file "rules-test")
               (:file "theme-test")
               (:file "draw-test")
               (:file "layout-test")
               (:file "input-test")
               (:file "surface-test")
               (:file "agent-test")
               (:file "probe-test")
               (:file "review-test")
               (:file "secret-capture-test")
               (:static-file "goldens.sexp")
               (:file "golden-test")
               (:file "text-support")
               (:file "text-measurer")
               (:file "text-edit-test")
               (:file "text-undo-test")
               (:file "text-move-test")
               (:file "text-bidi-test")
               (:file "text-composition-test")
               (:file "text-secret-test")
               (:file "text-host-test")
               (:file "text-walk-test")
               (:file "text-inside-secret-test")
               (:file "text-wrapping-measurer")
               (:file "text-repair-test")
               (:file "text-mark-test")
               (:file "access-support")
               (:file "access-words-test")
               (:file "access-tree-test")
               (:file "access-place-test")
               (:file "access-text-test")
               (:file "access-update-test")
               (:file "access-request-test")
               (:file "access-secret-test")
               (:file "access-more-test")
               (:file "access-review-test")
               (:static-file "access-goldens.sexp")
               (:file "access-golden-test")
               (:file "ui6-support")
               (:file "ui6-tray-test")
               (:file "ui6-drop-test")
               (:file "ui6-drop-source-test")
               (:file "ui6-drawing-test")
               (:file "ui6-row-key-test")
               (:file "ui6-constrained-test")
               (:file "ui6-apple-test")
               (:file "ui6-windows-test")
               (:file "ui6-more-test")
               (:file "ui6-window-size-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
