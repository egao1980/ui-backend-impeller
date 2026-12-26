(defsystem "ui-backend-impeller"
  :version "0.0.1"
  :description "A ui-protocol backend that draws every widget itself: the native-free core, and (next) an SDL3 window drawn with Impeller"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; Run A (cl-stack#1238): only the core. Run B adds the window and its native libraries here.
  :depends-on ("ui-backend-impeller/core")
  :in-order-to ((test-op (test-op "ui-backend-impeller/core/tests"))))

(defsystem "ui-backend-impeller/core"
  :version "0.0.1"
  :description "Drawn widgets for ui-protocol with no native code: node, state and rectangle to a canvas-protocol draw list; layout, rules, focus and input"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; Nothing that opens a window or touches a GPU, here or below: tests/core/closure-test.lisp.
  :depends-on ((:version "ui-protocol" "0.11.0")
               (:version "canvas-protocol" "0.17.0")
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
               ;; one widget: no run, no tree, no window
               (:file "rectangle")
               (:file "context")
               (:file "theme")
               (:file "paint")
               (:file "widget")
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
               (:file "facts")
               (:file "judge")
               (:file "focus")
               (:file "settle")
               (:file "values")
               (:file "actions")
               (:file "ranges")
               (:file "row-actions")
               (:file "text-actions")
               (:file "surface-actions")
               (:file "pointer-actions")
               (:file "input")
               (:file "run"))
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
               (:file "review-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
