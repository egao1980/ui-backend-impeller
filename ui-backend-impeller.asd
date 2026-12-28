(defsystem "ui-backend-impeller"
  :version "0.5.1"
  :description "A ui-protocol backend that draws every widget itself: ui-backend-rendered in an SDL3 window drawn with Impeller"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; The window (cl-stack#1238, run B). The core below loads and tests with no native library.
  :depends-on ((:version "ui-backend-rendered" "0.1.1")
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
               (:file "question-test")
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
  :version "0.5.1"
  :description "The old name of ui-backend-rendered, for systems that depend on it by this one. Goes in 0.6.0"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-rendered" "0.1.1")))
