(in-package #:ui-backend-impeller/tests)

;;; The case of loop-test with a visible window. On Windows it runs in
;;; ui-backend-impeller/client-tests, on a private desktop, elsewhere where CL_STACK_UI_MAY_SHOW
;;; is 1.

#+windows
(defun call-with-another-window (function)
  "FUNCTION on a function that is true while a window made here, not the backend's, is the active
one. Nothing has the foreground of a desktop that is not shown, GetForegroundWindow is 0 there; the
active window is the one that would have it, and a window that takes the focus becomes it."
  (cffi:with-foreign-strings ((class "Static" :encoding :utf-16le)
                              (title "other" :encoding :utf-16le))
    (let ((other (cffi:foreign-funcall
                  "CreateWindowExW" :uint32 0 :pointer class :pointer title
                                    :uint32 #x10CF0000 ; WS_VISIBLE, WS_OVERLAPPEDWINDOW
                                    :int 10 :int 10 :int 200 :int 100
                                    :pointer (cffi:null-pointer) :pointer (cffi:null-pointer)
                                    :pointer (cffi:null-pointer) :pointer (cffi:null-pointer)
                                    :pointer)))
      (unwind-protect
           (funcall function
                    (lambda ()
                      (cffi:pointer-eq other (cffi:foreign-funcall "GetActiveWindow" :pointer))))
        (cffi:foreign-funcall "DestroyWindow" :pointer other :int)))))

#-windows
(defun call-with-another-window (function)
  (funcall function nil))

(deftest a-window-that-is-shown
  ;; it is never minimised: restoring takes the focus
  (if (may-show-p)
      (call-with-another-window
       (lambda (other-active-p)
         (when other-active-p
           (ok (funcall other-active-p) "a window of somebody else has the focus"))
         (call-without-activation
          (lambda ()
            (with-session (run backend (label-program) :visible t)
              (ok (window:impeller-backend-visible-p backend))
              (ok (not (window-flag-p backend sdl:+sdl-window-hidden+)))
              (when other-active-p
                (ok (funcall other-active-p) "the person keeps the focus"))
              (ok (plusp (frames backend)))
              (send run '(:set :label "two"))
              (ok (> (colors (ui:ui-capture '("main") :run run)) 8)))))))
      (skip "a window may show only where CL_STACK_UI_MAY_SHOW is 1")))
