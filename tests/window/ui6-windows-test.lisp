(in-package #:ui-backend-impeller/tests)

;;; Every window node in a window of its own, with :WINDOWS :ALL. The windows stay hidden.

(defun windows-program ()
  "The windows \"one\" and \"two\", each with a text of the model and a button that sends (KEY)."
  (program (lambda (model)
             (loop for key in '("one" "two")
                   for name = (intern (string-upcase key) :keyword)
                   unless (equal key (getf model :gone))
                     collect (ui:window (list (ui:text (getf model name "text") :key "t")
                                              (ui:button "Go" :key "b" :on-click (list name)))
                                        :key key :title (string-upcase key)
                                        :on-close (list :closed key))))))

(defmacro with-windows ((run backend program) &body body)
  `(let ((,program (windows-program)))
     (with-session (,run ,backend ,program :windows :all)
       ,@body)))

(defun window-id (backend key)
  (sdl:sdl-get-window-id (window:impeller-window backend (list key))))

(defun title-of (backend key)
  (sdl:sdl-get-window-title (window:impeller-window backend (list key))))

(defun pixels-of (backend key)
  "(WIDTH HEIGHT) of the window KEY in pixels."
  (multiple-value-list (sdl3:window-size-in-pixels (window:impeller-window backend (list key)))))

(deftest-parametrize a-wrong-choice-of-windows ((value) (nil) (t) (:two) (2))
  (ok (signals (window:make-impeller-backend :windows value) 'type-error)))

(deftest a-window-for-each-window-node
  (with-windows (run backend program)
    (ok (equal (loop for (name count) on (window:impeller-backend-resources backend) by #'cddr
                     when (member name '(:windows :contexts :renderers :measurers))
                       collect (list name count))
               '((:windows 2) (:contexts 1) (:renderers 1) (:measurers 1)))
        "what draws is there once")
    (ok (equal (list (title-of backend "one") (title-of backend "two")) '("ONE" "TWO")))
    (ok (/= (window-id backend "one") (window-id backend "two")))
    (ok (= (window-id backend "one") (sdl:sdl-get-window-id (window:impeller-window backend)))
        "with no key path it is the active one")
    (ok (null (window:impeller-window backend '("three"))))
    (ok (equal (core:rendered-windows run) '(("one") ("two"))))
    (ok (member :windows (core:host-capabilities (core:rendered-backend-host backend))))
    (dolist (key '("one" "two"))
      (ok (logtest sdl:+sdl-window-hidden+
                   (sdl:sdl-get-window-flags (window:impeller-window backend (list key))))))
    (ui:ui-stop run)
    (ui:ui-run-step run)
    (ui:backend-stop backend)
    (ok (everything-gone-p backend))))

(deftest an-event-goes-to-its-window
  (with-windows (run backend program)
    (queue-key backend sdl:+sdlk-return+ :window-id (window-id backend "two"))
    (turn run)
    (ok (equal (program-log program) '((:two))))
    (queue-key backend sdl:+sdlk-return+ :window-id (window-id backend "one"))
    (turn run)
    (ok (equal (program-log program) '((:two) (:one))))
    (queue-event backend sdl:+sdl-event-window-focus-gained+ '(:struct sdl:sdl-window-event)
                 :window-id (window-id backend "two"))
    (turn run)
    (ok (equal (core:rendered-window run) '("two")))
    (queue-event backend sdl:+sdl-event-window-close-requested+ '(:struct sdl:sdl-window-event)
                 :window-id (window-id backend "one"))
    (turn run)
    (ok (equal (first (last (program-log program))) '(:closed "one")))
    (ok (ui:ui-run-live-p run))))

(deftest a-window-comes-and-goes
  (with-windows (run backend program)
    (let ((two (window-id backend "two")))
      (send run '(:set :gone "two"))
      (ok (eql (getf (window:impeller-backend-resources backend) :windows) 1))
      (ok (null (window:impeller-window backend '("two"))))
      ;; what SDL had queued for it
      (queue-key backend sdl:+sdlk-return+ :window-id two)
      (turn run)
      (ok (notany (lambda (message) (equal message '(:two))) (program-log program)))
      (send run '(:set :one "still here"))
      (ok (ui:ui-capture '("one") :run run))
      (send run '(:set :gone "one"))
      (ok (window:impeller-window backend '("two")) "the first can go too")
      (ok (eql (getf (window:impeller-backend-resources backend) :windows) 1))
      (ok (ui:ui-capture '("two") :run run) "what draws outlives the window it was made with")
      (send run '(:set :gone nil))
      (ok (eql (getf (window:impeller-backend-resources backend) :windows) 2)))))

(deftest each-window-has-its-size
  (with-windows (run backend program)
    (let ((before (pixels-of backend "one"))
          (window (window:impeller-window backend '("two"))))
      (sdl3:with-sdl3-float-traps
          (sdl3:check-sdl3-call (sdl:sdl-set-window-size window 500 200) "SDL_SetWindowSize")
        (sdl:sdl-sync-window window))
      (turn run)
      (ok (equal (pixels-of backend "one") before))
      (ok (equal (picture-size (ui:ui-capture '("two") :run run)) (pixels-of backend "two")))
      (ok (equal (picture-size (ui:ui-capture '("one") :run run)) before))
      (ok (not (equal (pixels-of backend "two") before))))))

(deftest a-frame-for-the-window-that-changed
  (with-windows (run backend program)
    (let ((frames (frames backend)) (one (ui:ui-capture '("one") :run run))
          (two (ui:ui-capture '("two") :run run)))
      (send run '(:set :two "changed"))
      (ok (= 1 (- (frames backend) frames)))
      (ok (same-picture-p one (ui:ui-capture '("one") :run run)))
      (ok (not (same-picture-p two (ui:ui-capture '("two") :run run)))))))

(deftest f6-on-windows-that-are-hidden
  (with-windows (run backend program)
    (queue-key backend sdl:+sdlk-f6+)
    (turn run)
    (ok (equal (core:rendered-window run) '("one")) "a hidden window cannot come to the front")
    (ok (logtest sdl:+sdl-window-hidden+
                 (sdl:sdl-get-window-flags (window:impeller-window backend '("two")))))))
