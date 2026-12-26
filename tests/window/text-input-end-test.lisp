(in-package #:ui-backend-impeller/tests)

;;; The ways out of a session that takes text, and whose word on the input method's windows counts.

(defun call-noting-the-end (backend function)
  "Call FUNCTION, which may end the session of BACKEND -> whether text input was on when the window
was destroyed: a list of what SDL said at each such event."
  (let* ((window (window:impeller-window backend)) (seen '())
         (token (sdl3:add-event-watch
                 (lambda (event)
                   (when (and (eq (getf event :type) :window) (eq (getf event :event) :destroyed))
                     (push (sdl3:text-input-active-p window) seen))))))
    (unwind-protect (progn (funcall function) seen)
      (sdl3:remove-event-watch token))))

(deftest text-input-stops-before-the-window-goes
  (with-session (run backend (field-program "ab"))
    (focus-on run "x")
    (editing-event run backend "ni")
    (ok (listening-p backend))
    (ok (equal (call-noting-the-end backend (lambda () (ui:backend-stop backend))) '(nil)))))

(deftest text-input-stops-after-an-error
  ;; the hook fails in a frame of the loop, and the error leaves RUN-UI
  (let* ((seen '()) (token nil) (on nil)
         (backend (window:make-impeller-backend
                   :visible nil :width 400 :height 300
                   :frame-hook (lambda (run)
                                 (let* ((backend (ui:ui-run-backend run))
                                        (window (window:impeller-window backend)))
                                   (setf on (listening-p backend)
                                         token (sdl3:add-event-watch
                                                (lambda (event)
                                                  (when (eq (getf event :event) :destroyed)
                                                    (push (sdl3:text-input-active-p window) seen)))))
                                   (error "the hook"))))))
    (unwind-protect
         (ok (typep (handler-case (ui:run-ui (window-of (ui:text-input "T" :key "x" :value ""
                                                                              :on-change :typed))
                                             :backend backend)
                      (error (condition) condition))
                    'error))
      (when token (sdl3:remove-event-watch token)))
    (ok on "the only field has the focus and takes text")
    (ok (equal seen '(nil)))
    (ok (everything-gone-p backend))))

(deftest a-person-has-the-last-word-on-the-hint
  (let* ((name "SDL_IME_IMPLEMENTED_UI") (before (uiop:getenv name)))
    (setf (uiop:getenv name) "candidates")
    (unwind-protect
         (with-session (run backend (field-program ""))
           (ok (equal (sdl:sdl-get-hint name) "candidates"))
           (focus-on run "x")
           (ok (listening-p backend)))
      ;; UIOP takes no variable away: what the backend sets anyway changes nothing for the others
      (setf (uiop:getenv name) (or before "composition")))))

(deftest a-composition-in-another-window-is-not-ours
  (with-session (run backend (field-program "ab"))
    (focus-on run "x")
    (cffi:with-foreign-string (pointer "ni" :encoding :utf-8)
      (queue-event backend sdl:+sdl-event-text-editing+ '(:struct sdl:sdl-text-editing-event)
                   :text pointer :start 0 :length 0
                   :window-id (1+ (sdl:sdl-get-window-id (window:impeller-window backend))))
      (turn run))
    (ok (null (core:rendered-composition run)))))
