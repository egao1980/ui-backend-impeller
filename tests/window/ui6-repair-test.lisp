(in-package #:ui-backend-impeller/tests)

;;; What a review of UI6 found, in windows that nobody sees. What needs one that shows is in
;;; ui6-repair-shown-test, what needs an assistive client's question in ui6-repair-access-test.

(defun call-with-function (name function body)
  "BODY while the exported function NAME is what FUNCTION makes of it."
  (let ((old (fdefinition name)))
    (unwind-protect (progn (setf (fdefinition name) (funcall function old))
                           (funcall body))
      (setf (fdefinition name) old))))

(defmacro with-function ((name old) replacement &body body)
  "BODY while the exported function NAME is REPLACEMENT, in which OLD is the function it was."
  `(call-with-function ',name (lambda (,old) (declare (ignorable ,old)) ,replacement)
                       (lambda () ,@body)))

;;; ---- the picture of a window that has just come ----

(deftest a-capture-before-the-end-of-the-turn
  (let ((program (program (lambda (model)
                            (list* (ui:window (list (ui:text "t")) :key "a" :title "A")
                                   (when (getf model :more)
                                     (list (ui:window (list (ui:text "t")) :key "b" :title "B"
                                                      :width 250 :height 150))))))))
    (with-session (run backend program :windows :all)
      (ui:ui-send '(:set :more t) run)
      (ui:ui-run-step run)
      (let ((early (picture-size (ui:ui-capture '("b") :run run))))
        (turn run)
        (ok (equal early (pixels-of backend "b")))
        (ok (equal early (picture-size (ui:ui-capture '("b") :run run))))))))

;;; ---- the system asks the program to end ----

(defun queue-quit ()
  (let ((union '(:union sdl:sdl-event)))
    (cffi:with-foreign-object (event union)
      (dotimes (i (cffi:foreign-type-size union))
        (setf (cffi:mem-aref event :uint8 i) 0))
      (setf (cffi:foreign-slot-value event union :type) sdl:+sdl-event-quit+)
      (sdl3:with-sdl3-float-traps (sdl:sdl-push-event event)))))

(defmacro on-platform ((platform) &body body)
  `(with-function (core:host-platform old) (lambda (host) (declare (ignore host)) ,platform)
     ,@body))

(defun closing-program ()
  "The windows \"one\" and \"two\", which tell of a close and stay; none shows while :HIDDEN."
  (program (lambda (model)
             (loop for key in '("one" "two")
                   collect (ui:window (list (ui:text "t"))
                                      :key key :title key :visible (not (getf model :hidden))
                                      :on-close (list :closed key))))))

(deftest a-quit-on-a-mac-asks-every-window
  (let ((program (closing-program)))
    (with-session (run backend program :windows :all)
      (on-platform (:apple)
        (queue-quit)
        (turn run)
        (ok (equal (program-log program) '((:closed "one") (:closed "two"))))
        (ok (ui:ui-run-live-p run) "the program decides")))))

(deftest a-quit-on-a-mac-asks-the-window-that-shows
  ;; one window of the system for both nodes: only the first shows
  (let ((program (closing-program)))
    (with-session (run backend program)
      (on-platform (:apple)
        (queue-quit)
        (turn run)
        (ok (equal (program-log program) '((:closed "one"))))
        (ok (ui:ui-run-live-p run))))))

(deftest a-quit-on-a-mac-ends-a-window-without-a-handler
  (with-session (run backend (label-program))
    (on-platform (:apple)
      (queue-quit)
      (turn run)
      (ng (ui:ui-run-live-p run)))))

(deftest-parametrize a-quit-with-no-window-ends-the-run
    ((windows) (:one) (:all))
  (let ((program (closing-program)))
    (with-session (run backend program :windows windows)
      (send run '(:set :hidden t))
      (on-platform (:apple)
        (queue-quit)
        (turn run)
        (ng (ui:ui-run-live-p run))
        (ng (find :closed (program-log program) :key #'first))))))

(deftest-parametrize a-quit-that-no-window-can-answer
    ;; with one window of the system only the first node shows, so the second cannot answer
    ((windows handled live)
     (:all '() nil)
     (:all '("two") t)
     (:one '("two") nil)
     (:one '("one") t))
  (let ((program (program (lambda (model)
                            (declare (ignore model))
                            (loop for key in '("one" "two")
                                  collect (apply #'ui:window (list (ui:text "t")) :key key :title key
                                                 (when (member key handled :test #'string=)
                                                   (list :on-close (list :closed key)))))))))
    (with-session (run backend program :windows windows)
      (on-platform (:apple)
        (queue-quit)
        (turn run)
        (ok (eq (and (ui:ui-run-live-p run) t) live))
        (ok (equal (program-log program)
                   (when live (list (list :closed (first handled))))))))))

(deftest a-quit-that-comes-with-a-close
  ;; SDL sends its quit with the close of the last window that shows
  (let ((program (closing-program)))
    (with-session (run backend program :windows :all)
      (on-platform (:apple)
        (queue-window-event backend sdl:+sdl-event-window-close-requested+)
        (queue-quit)
        (turn run)
        (ok (equal (program-log program) '((:closed "one") (:closed "two")))
            "no window is asked twice")
        (ok (ui:ui-run-live-p run))))))

(deftest a-quit-elsewhere-is-ignored
  (let ((program (closing-program)))
    (with-session (run backend program :windows :all)
      (on-platform (:other)
        (queue-quit)
        (turn run)
        (ok (null (program-log program)))
        (send run '(:set :hidden t))
        (queue-quit)
        (turn run)
        (ok (ui:ui-run-live-p run))))))

;;; ---- text input ----

(deftest text-input-starts-again-with-the-focus
  (with-session (run backend (window-of (ui:text-input "f" :key "f") (ui:button "b" :key "b")))
    (flet ((active-p () (sdl3:text-input-active-p (window:impeller-window backend)))
           (focus () (queue-window-event backend sdl:+sdl-event-window-focus-gained+) (turn run)))
      (ui:ui-act '("main" "f") :focus :run run)
      (turn run)
      (ok (active-p))
      ;; as a system does that ends it with the focus
      (sdl3:stop-text-input (window:impeller-window backend))
      (focus)
      (ok (active-p))
      (ui:ui-act '("main" "b") :focus :run run)
      (turn run)
      (focus)
      (ng (active-p) "not when no field has the focus"))))

;;; ---- whose size it is ----

(defun queue-size (backend width height)
  (queue-event backend sdl:+sdl-event-window-pixel-size-changed+ '(:struct sdl:sdl-window-event)
               :data1 width :data2 height))

(deftest a-rounded-size-is-no-persons
  ;; a density that is no whole number: SDL's size in its units is not a whole number of pixels
  (with-session (run backend (label-program))
    (flet ((core-size () (cddr (core:rendered-rectangle run '("main")))))
      (let ((size (core-size)))
        (destructuring-bind (width height) (window-size backend)
          (with-function (sdl3:window-pixel-density old) (lambda (window) (declare (ignore window)) 1.25)
            (queue-size backend (1+ width) (1+ height))
            (turn run)
            (ok (equal (core-size) size))
            (queue-size backend (+ width 4) height)
            (turn run)
            (ng (equal (core-size) size) "a person's")))))))

(deftest one-pixel-of-a-person
  ;; where a unit is a pixel nothing is rounded
  (with-session (run backend (label-program))
    (flet ((core-size () (cddr (core:rendered-rectangle run '("main")))))
      (let ((size (core-size)))
        (destructuring-bind (width height) (window-size backend)
          (with-function (sdl3:window-pixel-density old) (lambda (window) (declare (ignore window)) 1.0)
            (queue-size backend (1+ width) height)
            (turn run)
            (ng (equal (core-size) size))))))))

;;; ---- the function of a tray's entry failed ----

(deftest a-failure-in-a-tray-is-a-backend-error
  (with-session (run backend (label-program))
    (let ((told '()) (failed nil))
      (with-function (sdl3:poll-event old)
          (lambda ()
            (if failed
                (funcall old)
                (progn (setf failed t)
                       (error 'sdl3:sdl3-tray-error
                              :cause (make-condition 'simple-error :format-control "no")))))
        (handler-bind ((ui:ui-backend-error
                         (lambda (condition)
                           (push condition told)
                           (invoke-restart (find-restart 'continue condition)))))
          (send run '(:set :label "two"))
          (turn run)))
      (ok (= (length told) 1))
      (ok (typep (ui:ui-error-cause (first told)) 'sdl3:sdl3-tray-error))
      (ok (ui:ui-run-live-p run)))))
