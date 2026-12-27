(in-package #:ui-backend-impeller/tests)

;;; Frame times of a tree of 3002 nodes: a window, a text and 3000 text inputs with keys, the
;;; shape of MANY-INPUTS in ui-protocol's tests/reconcile-scale-test. It measures and judges
;;; nothing but that a frame came. It runs with CL_STACK_UI_MEASURE=1, on a hidden window.

(defconstant +gl-renderer+ #x1F01 "GL_RENDERER of the OpenGL headers.")

(defparameter *measured-frames* 40)

(defun many-fields (shape)
  "3002 nodes: a window, a text, and 100 stacks of 29 text inputs, or with the SHAPE :FLAT 3000
text inputs in the window itself."
  (program (lambda (model)
             (flet ((field (i)
                      (ui:text-input (format nil "n~D" i) :key i :value (getf model i ""))))
               (ui:window (list* (ui:text (getf model :label "0") :key "count")
                                 (if (eq :flat shape)
                                     (loop for i below 3000 collect (field i))
                                     (loop for group below 100
                                           collect (ui:stack (loop for i from (* 29 group) below (* 29 (1+ group))
                                                                   collect (field i))
                                                             :key (list :group group)))))
                          :key "main" :title "3002")))))

(defun count-nodes (snapshot)
  (loop for (nil nil nil children) in snapshot sum (1+ (count-nodes children))))

(defun driver-name ()
  "What draws, in the driver's own words: a number says nothing without it."
  (let ((get-string (sdl:sdl-gl-get-proc-address "glGetString")))
    (or (and (cffi:pointerp get-string) (not (cffi:null-pointer-p get-string))
             (cffi:pointerp (sdl:sdl-gl-get-current-context))
             (cffi:foreign-funcall-pointer get-string () :unsigned-int +gl-renderer+ :string))
        "no OpenGL")))

(defun milliseconds (function)
  (let ((start (get-internal-real-time)))
    (funcall function)
    (/ (* 1000.0 (- (get-internal-real-time) start)) internal-time-units-per-second)))

(defun report-times (what times)
  (let ((sorted (sort (copy-list times) #'<)))
    (format t "~&~A: median ~,1F ms, worst ~,1F ms, of ~D~%"
            what (nth (floor (length sorted) 2) sorted) (first (last sorted)) (length sorted))))

(deftest frame-times-of-3002-nodes
  (let ((shape (cdr (assoc (uiop:getenv "CL_STACK_UI_MEASURE") '(("1" . :groups) ("flat" . :flat))
                           :test #'equal))))
    (if shape
        (let ((driver nil) (program (many-fields shape)) (start (get-internal-real-time)))
          (with-session (run backend program :width 800 :height 600
                                             :frame-hook (lambda (run)
                                                           (declare (ignore run))
                                                           (setf driver
                                                                 (or driver (driver-name)))))
            (ok (= 3002 (count-nodes (core:rendered-snapshot run))))
            (let ((frames (frames backend))
                  (started (/ (- (get-internal-real-time) start)
                              (float internal-time-units-per-second))))
              (flet ((measure (what act)
                       (report-times what (loop for i below *measured-frames*
                                                collect (milliseconds
                                                         (lambda ()
                                                           (funcall act i)
                                                           (ui:ui-run-step run)
                                                           (ui:backend-wait backend run 0)))))))
                (measure "a text changes, message to swap"
                         (lambda (i) (ui:ui-send (list :set :label (format nil "~D" i)) run)))
                (measure "a field in view changes"
                         (lambda (i) (ui:ui-send (list :set 3 (format nil "~D" i)) run)))
                (measure "a field out of view changes"
                         (lambda (i) (ui:ui-send (list :set 2800 (format nil "~D" i)) run)))
                (measure "the pointer moves"
                         (lambda (i)
                           (core:rendered-input
                            run (list :pointer-move :x 200 :y (+ 40 (* 10 (mod i 40))))))))
              (format t "~&~A, driver: ~A; ~A ~A; first frame after ~,1F s~%" shape driver
                      (lisp-implementation-type) (lisp-implementation-version) started)
              (ok (>= (- (frames backend) frames) *measured-frames*) "frames were drawn"))))
        (skip "CL_STACK_UI_MEASURE is not 1 or flat"))))
