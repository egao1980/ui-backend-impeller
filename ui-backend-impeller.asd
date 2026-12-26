(defsystem "ui-backend-impeller"
  :version "0.2.0"
  :description "A ui-protocol backend that draws every widget itself: the native-free core in an SDL3 window drawn with Impeller"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; The window (cl-stack#1238, run B). The core below loads and tests with no native library.
  :depends-on ("ui-backend-impeller/core"
               (:version "canvas-backend-impeller" "0.1.1")
               (:version "cl-stack-impeller" "1.4.0.1")
               (:version "cl-stack-sdl3" "3.4.22.2")
               (:version "image-protocol" "0.4.0")
               (:version "bordeaux-threads" "0.9.4"))
  :pathname "src/window"
  :serial t
  :components ((:file "package")
               (:file "event")
               (:file "backend")
               (:file "host")
               (:file "session")
               (:file "window")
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
               (:file "text-input-end-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))

(defsystem "ui-backend-impeller/core"
  :version "0.2.0"
  :description "Drawn widgets for ui-protocol with no native code: node, state and rectangle to a canvas-protocol draw list; layout, rules, focus and input"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; Nothing that opens a window or touches a GPU, here or below: tests/core/closure-test.lisp.
  :depends-on ((:version "ui-protocol" "0.16.0")
               (:version "canvas-protocol" "0.17.0")
               (:version "cl-stack-unicode" "0.1.1")
               ;; brings optimize-protocol and optimize-backend-cassowary
               (:version "ui-layout" "0.2.1")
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
               (:file "bars")
               (:file "fields")
               (:file "controls")
               (:file "containers")
               (:file "rows")
               (:file "table")
               (:file "surfaces")
               (:file "host")
               (:file "native")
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
               (:file "text-actions")
               (:file "input")
               (:file "composition")
               (:file "run")
               (:file "accessibility-text")
               (:file "accessibility-nodes")
               (:file "accessibility-parts")
               (:file "accessibility-runs")
               (:file "accessibility")
               (:file "accessibility-requests"))
  :in-order-to ((test-op (test-op "ui-backend-impeller/core/tests"))))

(defsystem "ui-backend-impeller/core/tests"
  :depends-on ("ui-backend-impeller/core"
               "ui-protocol/headless"
               "ui-protocol/gallery"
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
               (:file "access-review-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
