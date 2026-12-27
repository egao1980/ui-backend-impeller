(in-package #:ui-backend-impeller/tests)

;;; RUN-UI blocked in SDL's wait on one thread, the case on another. Waits are bounds: a case
;;; never says that something is fast.

(deftest a-second-thread
  (let ((program (label-program)))
    (with-loop (run backend value program)
      (testing "a message"
        (ui:ui-send '(:set :label "two") run)
        (ok (wait-until (lambda () (equal (getf (ui:ui-model run) :label) "two")))))
      (testing "an action"
        (ui:ui-act '("main" "go") :click :run run)
        (ok (wait-until (lambda () (member :pressed (program-log program))))))
      (testing "the tree"
        (ok (search "two" (prin1-to-string (ui:ui-tree :run run)))))
      (testing "a picture"
        (ok (equal (picture-size (ui:ui-capture '("main") :run run))
                   (on-ui (run) (window-size backend)))))
      (testing "the end"
        (ui:ui-stop run)
        (ok (equal (funcall value) '(:label "two")) "RUN-UI answers the model")
        (ok (everything-gone-p backend))))))

(deftest-parametrize a-way-out
    ((title leave)
     ("the program quits"
      (lambda (run backend) (declare (ignore backend)) (ui:ui-send :leave run)))
     ("UI-STOP"
      (lambda (run backend) (declare (ignore backend)) (ui:ui-stop run)))
     ("the window is closed and nobody asked to be told"
      (lambda (run backend)
        (on-ui (run) (queue-window-event backend sdl:+sdl-event-window-close-requested+)))))
  (testing title
    (let ((program (program (lambda (model)
                              (declare (ignore model))
                              (ui:window (list (ui:button "x" :key "x" :enabled nil))
                                         :key "main" :title "T"))
                            :init '(:kept 1)
                            :update (lambda (model message)
                                      (if (eq message :leave) (values model :quit) model)))))
      (with-loop (run backend value program)
        (funcall leave run backend)
        (ok (equal (funcall value) '(:kept 1)))
        (ok (eq (ui:ui-run-state run) :done))
        (ok (everything-gone-p backend))))))

(deftest an-idle-loop-sleeps
  (with-loop (run backend value (label-program))
    (let ((wakes (wakes backend)) (frames (frames backend)))
      (sleep 1)
      ;; a loop that polls once a frame would count 60; the system may send an event of its own
      (ok (<= (- (wakes backend) wakes) 5))
      (ok (<= (- (frames backend) frames) 1)))))

(deftest wakes-are-coalesced
  (let* ((program (label-program)) (busy (bt:make-semaphore)) (go-on (bt:make-semaphore)))
    (with-loop (run backend value program)
      (let ((wakes (wakes backend)) (frames (frames backend)))
        (ui:ui-call (lambda ()
                      (bt:signal-semaphore busy)
                      (bt:wait-on-semaphore go-on :timeout 20))
                    :run run)
        (ok (bt:wait-on-semaphore busy :timeout 20) "the UI thread is busy")
        (unwind-protect
             (dotimes (i 1000) (ui:ui-send (list :set :label (format nil "~D" i)) run))
          (bt:signal-semaphore go-on))
        (ok (wait-until (lambda () (equal (getf (ui:ui-model run) :label) "999"))))
        (ui:ui-call (constantly t) :run run :wait t)
        (ok (= (length (program-log program)) 1000) "every message arrived")
        ;; one for the call, one for all the messages, one for the call after them, and a few
        ;; the system may add
        (ok (<= (- (wakes backend) wakes) 10))
        (ok (<= (- (frames backend) frames) 3) "nor is there a frame for each")))))

(deftest a-timer-wakes-the-loop
  (let ((program (program (lambda (model)
                            (declare (ignore model))
                            (ui:window (list (ui:text "x" :key "x")) :key "main" :title "T"))
                          :subscriptions (list (ui:every 1/20 :tick)))))
    (with-loop (run backend value program)
      (ok (wait-until (lambda () (<= 3 (length (program-log program)))))
          "nobody else wakes it"))))

(deftest a-timer-shows-what-changed
  ;; a tooltip is the core's own timer: no message, no commit, only a picture
  (let ((shown nil))
    (with-loop (run backend value (window-of (ui:button "Go" :key "go" :tooltip "There"))
                    :frame-hook (lambda (run)
                                  (when (search "There" (prin1-to-string
                                                         (core:rendered-draw-list run)))
                                    (setf shown t))))
      (on-ui (run)
        (destructuring-bind (x y width height) (core:rendered-rectangle run '("main" "go"))
          (core:rendered-input run (list :pointer-move :x (+ x (/ width 2))
                                         :y (+ y (/ height 2))))))
      (ok (wait-until (lambda () shown)) "nobody else wakes it"))))

(deftest two-runs-after-each-other
  (dolist (label '("first" "second"))
    (testing label
      (with-loop (run backend value (label-program))
        (ok (> (colors (ui:ui-capture '("main") :run run)) 8))
        (ui:ui-stop run)
        (funcall value)
        (ok (everything-gone-p backend))))))

#+windows
(defun foreground-window ()
  "The address of the window the person works in."
  (cffi:pointer-address (cffi:foreign-funcall "GetForegroundWindow" :pointer)))

(defun call-without-activation (function)
  "FUNCTION while SDL shows windows without giving them the focus."
  (sdl:sdl-set-hint "SDL_WINDOW_ACTIVATE_WHEN_SHOWN" "0")
  (unwind-protect (funcall function)
    (sdl:sdl-reset-hint "SDL_WINDOW_ACTIVATE_WHEN_SHOWN")))

(deftest a-window-that-is-shown
  ;; the one case with a visible window. It is never minimised: restoring takes the focus
  (if (equal (uiop:getenv "CL_STACK_UI_MAY_SHOW") "1")
      (call-without-activation
       (lambda ()
         (with-session (run backend (label-program) :visible t)
           (ok (window:impeller-backend-visible-p backend))
           (ok (not (window-flag-p backend sdl:+sdl-window-hidden+)))
           #+windows
           (ok (/= (foreground-window)
                   (cffi:pointer-address
                    (sdl:sdl-get-pointer-property
                     (sdl:sdl-get-window-properties (window:impeller-window backend))
                     "SDL.window.win32.hwnd" (cffi:null-pointer))))
               "the person keeps the focus")
           (ok (plusp (frames backend)))
           (send run '(:set :label "two"))
           (ok (> (colors (ui:ui-capture '("main") :run run)) 8)))))
      (skip "a window may show only where CL_STACK_UI_MAY_SHOW is 1")))
