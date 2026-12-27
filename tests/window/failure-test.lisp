(in-package #:ui-backend-impeller/tests)

;;; What cannot be opened, and a frame that cannot be drawn.

(defun call-with-video-driver (name function)
  "FUNCTION while SDL is told to use the video driver NAME, also where the environment names one."
  (sdl:sdl-set-hint-with-priority "SDL_VIDEO_DRIVER" name sdl:+sdl-hint-override+)
  (unwind-protect (funcall function)
    ;; to what the environment says
    (sdl:sdl-reset-hint "SDL_VIDEO_DRIVER")))

(deftest-parametrize a-start-that-fails
    ((title driver)
     ("no display: SDL does not open" "no-such-driver")
     (#+darwin "no Metal: the window does not open" #-darwin "no OpenGL: the window does not open"
      "dummy"))
  (testing title
    (let ((backend (window:make-impeller-backend :visible nil :width 400 :height 300)))
      (let ((condition (call-with-video-driver
                        driver
                        (lambda ()
                          (handler-case
                              (ui:run-ui (label-program) :backend backend)
                            (ui:ui-backend-error (condition) condition))))))
        (ok (typep condition 'ui:ui-backend-error))
        (ok (eq (ui:ui-error-operation condition) 'ui:backend-start))
        (ok (typep (ui:ui-error-cause condition) 'sdl3:sdl3-error)))
      (ok (everything-gone-p backend) "what was open is closed")
      (ok (null (ui:backend-stop backend)) "stopping it again does nothing"))
    (with-session (run backend (label-program))
      (ok (plusp (frames backend)) "the next start works"))))

(defun picture-program ()
  "A label and, while the model's :BAD, an image whose source no renderer can draw."
  (program (lambda (model)
             (ui:window (list* (ui:text (getf model :label) :key "label")
                               (when (getf model :bad)
                                 (list (ui:image "bad" :alt "bad" :width 40 :height 40
                                                       :key "image"))))
                        :key "main" :title "T"))
           :init '(:label "one")))

(defun images (name)
  (declare (ignore name))
  :no-image)

(defun failing-frame (run restart)
  "Make a frame of RUN fail and invoke RESTART -> the conditions."
  (let ((conditions '()))
    (handler-bind ((ui:ui-backend-error
                     (lambda (condition)
                       (push condition conditions)
                       (when (rest conditions) (error "it failed again: ~A" condition))
                       (invoke-restart (find-restart restart condition)))))
      (send run '(:set :bad t)))
    conditions))

(deftest a-frame-that-fails
  (testing "CONTINUE leaves it out"
    (with-session (run backend (picture-program) :images #'images)
      (let* ((frames (frames backend)) (conditions (failing-frame run 'continue)))
        (ok (= (length conditions) 1) "once: the same picture is not tried again")
        (ok (typep (ui:ui-error-cause (first conditions)) 'canvas:unsupported-draw-operation))
        (ok (ui:ui-run-live-p run))
        (ok (= (frames backend) frames) "it is not counted")
        (send run '(:set :bad nil))
        (ok (= (frames backend) (+ frames 1)) "the next change is drawn")
        (ok (> (colors (ui:ui-capture '("main") :run run)) 8)))))
  (testing "ABORT-RUN ends the run"
    (with-session (run backend (picture-program) :images #'images)
      (failing-frame run 'ui:abort-run)
      (ok (eq (ui:ui-run-state run) :aborted)))))

(deftest a-hook-that-fails
  (let ((fail nil))
    (with-session (run backend (label-program)
                       :frame-hook (lambda (run)
                                     (declare (ignore run))
                                     (when fail (setf fail nil) (error "no disk"))))
      (setf fail t)
      (let ((condition nil))
        (handler-bind ((ui:ui-backend-error
                         (lambda (c) (setf condition c) (invoke-restart (find-restart 'continue c)))))
          (send run '(:set :label "two")))
        (ok (typep condition 'ui:ui-backend-error))
        (ok (search "no disk" (princ-to-string (ui:ui-error-cause condition)))))
      (let ((frames (frames backend)))
        (send run '(:set :label "three"))
        (ok (= (frames backend) (+ frames 1)))))))

(deftest an-error-nobody-handles
  ;; it leaves RUN-UI, which closes everything on the way
  (let* ((backend (window:make-impeller-backend :visible nil :width 400 :height 300
                                                :images #'images))
         (program (picture-program)))
    (setf (getf (slot-value program 'init) :bad) t)
    (ok (typep (handler-case (ui:run-ui program :backend backend)
                 (ui:ui-backend-error (condition) condition))
               'ui:ui-backend-error))
    (ok (everything-gone-p backend))))

(deftest float-traps-are-the-callers-own
  (flet ((divide (x y)
           (declare (notinline /))
           (/ x y)))
    (let ((trapped (nth-value 1 (ignore-errors (divide 1.0 0.0)))))
      (with-session (run backend (label-program))
        (send run '(:set :label "two"))
        (ui:ui-capture '("main") :run run)
        (ok (eq (type-of (nth-value 1 (ignore-errors (divide 1.0 0.0)))) (type-of trapped))
            "between two calls"))
      (ok (eq (type-of (nth-value 1 (ignore-errors (divide 1.0 0.0)))) (type-of trapped))
          "after the end"))))
