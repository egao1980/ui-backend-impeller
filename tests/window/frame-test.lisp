(in-package #:ui-backend-impeller/tests)

;;; When a frame is drawn, and what is counted. No case measures time.

(deftest a-frame-when-something-changed
  (with-session (run backend (label-program))
    (let ((frames (frames backend)))
      (ok (plusp frames) "the first mount is drawn")
      (send run :nothing)
      (turn run)
      (ok (= (frames backend) frames) "a message that changes nothing draws nothing")
      (send run '(:set :label "two"))
      (ok (= (frames backend) (+ frames 1)) "one change, one frame")
      (send run '(:set :label "two"))
      (ok (= (frames backend) (+ frames 1)) "the same again, none"))))

(deftest a-burst-is-one-frame
  (with-session (run backend (label-program))
    (let ((frames (frames backend)))
      (dotimes (i 10)
        (ui:ui-send (list :set :label (format nil "label ~D" i)) run)
        (queue-key backend sdl:+sdlk-tab+))
      (turn run)
      (ok (equal (getf (ui:ui-model run) :label) "label 9"))
      (ok (= (frames backend) (+ frames 1))))))

(deftest an-exposed-window-is-drawn-again
  (with-session (run backend (label-program))
    (let ((frames (frames backend)))
      (queue-window-event backend sdl:+sdl-event-window-exposed+)
      (turn run)
      (ok (= (frames backend) (+ frames 1))))))

(deftest a-minimised-window-is-not-drawn
  ;; the events alone: a window that is really restored takes the focus from the person
  (with-session (run backend (label-program))
    (queue-window-event backend sdl:+sdl-event-window-minimized+)
    (turn run)
    (let ((frames (frames backend)))
      (send run '(:set :label "two"))
      (ok (= (frames backend) frames))
      (ok (equal (picture-size (ui:ui-capture '("main") :run run)) (window-size backend))
          "a capture needs no frame")
      (queue-window-event backend sdl:+sdl-event-window-restored+)
      (turn run)
      (ok (= (frames backend) (+ frames 1)) "what was missed comes in one frame"))))

(deftest what-is-counted
  (with-session (run backend (label-program))
    (send run '(:set :label "two"))
    (let ((statistics (window:impeller-frame-statistics backend)))
      (ok (typep (getf statistics :frames) '(integer 2)))
      (ok (typep (getf statistics :wakes) '(integer 0)))
      (dolist (part '(:update :draw :swap))
        (testing (string-downcase part)
          (destructuring-bind (last worst) (getf statistics part)
            (ok (<= 0 last worst) "milliseconds, the last and the worst"))))
      (setf (getf statistics :frames) 0)
      (ok (plusp (frames backend)) "the answer is the caller's own"))))

(deftest a-hook-after-each-frame
  (let ((seen '()))
    (with-session (run backend (label-program)
                       :frame-hook (lambda (run)
                                     (push (list (ui:ui-run-live-p run)
                                                 (picture-size (ui:ui-capture '("main") :run run)))
                                           seen)))
      (send run '(:set :label "two"))
      (ok (= (length seen) (frames backend)) "once a frame")
      (ok (every (lambda (call) (equal call (list t (window-size backend)))) seen)
          "it can take the picture: this is how a demo is recorded"))))
