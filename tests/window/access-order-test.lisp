(in-package #:ui-backend-impeller/tests)

;;; What ends the process when it is wrong, held where it can be seen before: the state in which the
;;; window's messages are handled, the order of the end, and where an error is told.

(defun traps-masked-p ()
  "True when an overflow and a division by zero go through here."
  (let ((most (list most-positive-double-float)) (zero (list 0d0)))
    (handler-case (progn (* 10 (first most)) (/ 1d0 (first zero)) t)
      (arithmetic-error () nil))))

(defun call-with-name-function (function name-function)
  "FUNCTION on a text for which the core calls NAME-FUNCTION when it makes its node."
  (let* ((text (ui:text "x" :key "label"))
         (method (eval `(defmethod ui:node-name ((node (eql ',text))) (funcall ,name-function)))))
    (unwind-protect (funcall function text)
      (remove-method #'ui:node-name method))))

(deftest the-messages-are-handled-with-the-traps-masked
  ;; the question lies in the thread's queue, as one of the system's, and SDL's own loop takes it
  (ng (traps-masked-p) "they are not masked here")
  (let ((seen '()))
    (call-with-name-function
     (lambda (text)
       (with-session (run backend (window-of text))
         (setf seen '())
         (user32 "PostMessageW" :int :pointer (cffi:make-pointer (window-handle backend))
                                     :uint32 #x3D :uint64 0 :int64 -25)
         (ui:backend-wait backend run 1/50)
         (ok (eql (told backend :trees) 1) "asked by the loop")
         (ok seen)
         (ok (every #'identity seen) "masked in the tree function")))
     (lambda () (push (traps-masked-p) seen) "x"))))

(deftest-parametrize the-adapter-goes-before-the-window
    ((broken) :ids ("at-a-stop" "at-an-error-of-the-program")
     (nil)
     (t))
  (sdl3:open-sdl3)
  (unwind-protect
       (let* ((seen '())
              (backend (window:make-impeller-backend :visible nil))
              (run (ui:make-ui-run (window-of (ui:text "x" :key "x")) backend))
              (watch (sdl3:add-event-watch
                      (lambda (event)
                        (when (eq (getf event :event) :destroyed)
                          (push (cl-stack-accesskit:accesskit-live-counts) seen))))))
         (unwind-protect
              (handler-case
                  (progn (ui:ui-run-start run)
                         (ask-for-the-tree backend)
                         (when broken
                           (ui:ui-call (lambda () (error "the program is broken")) :run run)
                           (ui:backend-wait backend run 0)))
                (error () nil))
           (ui:backend-stop backend)
           (sdl3:remove-event-watch watch))
         (ok (equal (mapcar (lambda (counts) (getf counts :adapters)) seen) '(0))))
    (sdl3:close-sdl3)))

(deftest a-failure-is-told-at-the-end-of-a-turn
  ;; a handler may leave by a throw, which must not go through the system's frames
  (call-with-a-broken-text
   (lambda (broken)
     (with-session (run backend (broken-program broken :broken t))
       (ok (handler-case (progn (ask-for-the-tree backend) t)
             (warning () nil))
           "not where the system asks")
       (ok (told backend :error))
       (ok (eq (handler-case (send run '(:set :button "Stay"))
                 (warning () :told))
               :told))
       (ok (handler-case (progn (send run '(:set :button "Away")) t)
             (warning () nil))
           "once, also when the handler left")))))
