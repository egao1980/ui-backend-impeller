(in-package #:ui-backend-impeller/tests)

;;; What the solver and the reviewer tried by hand: sizes from two sides, a hook that leaves in
;;; the middle of a live resize, a backend that is open already, senders that race the close.
;;; No case measures time.

(defun sized-program ()
  "A window that reports its size. The model says its :WIDTH, and the text :LABEL."
  (program (lambda (model)
             (ui:window (list (ui:text (getf model :label) :key "label")
                              (ui:button "Go" :key "go" :on-click :pressed))
                        :key "main" :title "T" :on-resize :resized
                        :width (getf model :width) :height 240))
           :init '(:width 320 :label "one")))

(defun resize-to (backend width height)
  "A person's resize to WIDTH by HEIGHT units."
  (destructuring-bind (width height) (in-pixels backend width height)
    (resize-window backend width height)))

;;; ---- sizes ----

(deftest the-program-and-a-person-size-the-window
  (with-session (run backend (sized-program) :width nil :height nil)
    (resize-to backend 500 350)
    (turn run)
    (ok (equal (window-size backend) (in-pixels backend 500 350)))
    (send run '(:set :label "two"))
    (ok (equal (window-size backend) (in-pixels backend 500 350))
        "a commit with the same width leaves the person's size alone")
    (send run '(:set :width 480))
    (ok (equal (window-size backend) (in-pixels backend 480 350))
        "a new width moves that axis, and no other")
    (ok (equal (core:rendered-rectangle run '("main")) '(0 0 480 350)))))

(deftest a-scale-between-two-whole-ones
  (let ((program (sized-program)))
    (with-session (run backend program :width nil :height nil)
      (core:rendered-input run '(:scale :scale 5/4))
      ;; X11 answers later than the call returns
      (wait-until (lambda () (turn run) (equal (window-size backend) '(400 300))))
      (ok (= (core:rendered-backend-scale backend) 5/4))
      (ok (equal (window-size backend) '(400 300)) "320 by 240 units")
      (ok (equal (core:rendered-rectangle run '("main")) '(0 0 320 240)))
      (ok (equal (picture-size (ui:ui-capture '("main") :run run)) '(400 300)))
      (ok (null (program-log program)) "its own size is not reported back"))))

(deftest a-click-between-two-sizes
  (let ((program (sized-program)))
    (with-session (run backend program :width nil :height nil)
      (destructuring-bind (x y width height) (core:rendered-rectangle run '("main" "go"))
        (let ((at (list :button 1 :clicks 1
                        :x (float (* (core:rendered-backend-scale backend) (+ x (/ width 2))) 1.0)
                        :y (float (* (core:rendered-backend-scale backend) (+ y (/ height 2)))
                                  1.0)))
              (button '(:struct sdl:sdl-mouse-button-event)))
          (resize-to backend 450 310)
          (apply #'queue-event backend sdl:+sdl-event-mouse-button-down+ button :down t at)
          (resize-to backend 520 320)
          (apply #'queue-event backend sdl:+sdl-event-mouse-button-up+ button at)
          (turn run)
          (ok (equal (program-log program) '((:resized 520 320) :pressed))
              "one size, the last, and the click in the layout that is seen"))))))

;;; ---- a hook that leaves ----

(defun next-frame-errors (run)
  "The errors of the next turn of RUN, each frame left out."
  (let ((conditions '()))
    (handler-bind ((ui:ui-backend-error
                     (lambda (condition)
                       (push condition conditions)
                       (invoke-restart (find-restart 'continue condition)))))
      (turn run))
    (nreverse conditions)))

(deftest-parametrize a-hook-that-leaves-a-live-resize
    ((title leave)
     ("an error" (lambda () (error "no disk")))
     ("a throw" (lambda () (throw 'out nil))))
  (testing title
    (let ((leave-p nil))
      (with-session (run backend (label-program)
                         :frame-hook (lambda (run)
                                       (declare (ignore run))
                                       (when leave-p
                                         (setf leave-p nil)
                                         (funcall leave))))
        (setf leave-p t)
        (ok (eq :returned (catch 'out (resize-to backend 500 350) :returned))
            "it stops at SDL's frames")
        (ok (not leave-p) "the hook ran in the resize")
        (let ((conditions (next-frame-errors run)))
          (ok (= (length conditions) 1) "told once, by the next turn")
          (ok (eq (ui:ui-error-operation (first conditions)) :frame)))
        (let ((frames (frames backend)))
          (send run '(:set :label "two"))
          (ok (= (frames backend) (1+ frames)) "the next change is drawn"))))))

(deftest-parametrize a-hook-that-stops-the-backend
    ((title change)
     ("in a live resize" (lambda (run backend)
                           (declare (ignore run))
                           (resize-to backend 500 350)))
     ("in a frame of a turn" (lambda (run backend)
                               (declare (ignore backend))
                               (send run '(:set :label "two")))))
  (testing title
    (let ((stop-p nil))
      (with-session (run backend (label-program)
                         :frame-hook (lambda (run)
                                       (when stop-p
                                         (setf stop-p nil)
                                         (ui:backend-stop (ui:ui-run-backend run)))))
        (setf stop-p t)
        (funcall change run backend)
        (turn run)
        (ok (not stop-p) "the hook ran")
        (ok (everything-gone-p backend))))))

;;; ---- starts ----

(deftest a-second-start-on-an-open-backend
  (with-session (run backend (label-program))
    (let ((window (window:impeller-window backend))
          (other (ui:make-ui-run (label-program) backend)))
      (ok (eq (handler-case (ui:ui-run-start other)
                (ui:ui-backend-error (condition) (ui:ui-error-operation condition)))
              'ui:backend-start))
      (ok (cffi:pointer-eq window (window:impeller-window backend)) "the first window stays")
      (let ((frames (frames backend)))
        (send run '(:set :label "two"))
        (ok (= (frames backend) (1+ frames)) "and is drawn")))))

(deftest a-run-closed-to-agents
  (let* ((program (label-program))
         (backend (window:make-impeller-backend :visible nil :width 400 :height 300))
         (run (ui:make-ui-run program backend :agent-access :none)))
    (unwind-protect
         (progn
           (ui:ui-run-start run)
           (turn run)
           (ok (plusp (frames backend)))
           (queue-key backend sdl:+sdlk-return+)
           (turn run)
           (ok (equal (program-log program) '(:pressed)))
           (ui:ui-stop run)
           (ui:ui-run-step run))
      (ui:backend-stop backend))))

(deftest a-driver-without-a-screen-saver-call
  ;; the driver "dummy" cannot switch the block off; it has no OpenGL window either
  (let* ((backend (window:make-impeller-backend :visible nil :width 400 :height 300))
         (condition (call-with-video-driver
                     "dummy"
                     (lambda ()
                       (handler-case (ui:run-ui (label-program) :backend backend)
                         (ui:ui-backend-error (condition) condition))))))
    (ok (not (search "ScreenSaver" (princ-to-string (ui:ui-error-cause condition))))
        "the start goes on to what it cannot do without")
    (ok (everything-gone-p backend))))

;;; ---- turns ----

(deftest a-minimised-window-that-owes-a-frame-sleeps
  (with-session (run backend (label-program))
    (queue-window-event backend sdl:+sdl-event-window-minimized+)
    (turn run)
    (send run '(:set :label "two"))
    (let ((frames (frames backend)) (wakes (wakes backend)))
      ;; only a turn that waits counts a wake; one that has a frame to draw looks and goes on
      (queue-key backend sdl:+sdlk-f13+)
      (ok (ui:backend-wait backend run 1))
      (ok (= (wakes backend) (1+ wakes)) "it waited for the event")
      (ok (= (frames backend) frames) "and drew nothing")
      (queue-window-event backend sdl:+sdl-event-window-restored+)
      (turn run)
      (ok (= (frames backend) (1+ frames)) "what was missed is one frame"))))

(deftest a-message-taken-by-the-frames-own-step
  (let ((message nil) (program (label-program)))
    (with-session (run backend program
                       :frame-hook (lambda (run)
                                     (when message
                                       (ui:ui-send (shiftf message nil) run))))
      (ui:ui-send '(:set :label "two") run)
      (ui:ui-run-step run)
      (setf message :late)
      ;; nothing is queued: there is a frame to draw, and its hook sends
      (let ((answer (ui:backend-wait backend run 0)))
        (ok (member :late (program-log program)) "the frame's step took it")
        (ok answer "so something was taken")))))

(deftest a-frame-alone-is-not-taken
  (with-session (run backend (label-program))
    (let ((frames (frames backend)))
      (ui:ui-send '(:set :label "two") run)
      (ui:ui-run-step run)
      (ok (not (ui:backend-wait backend run 0)))
      (ok (= (frames backend) (1+ frames))))))

(deftest events-of-another-window
  (let ((program (label-program)))
    (with-session (run backend program)
      (let ((other (1+ (sdl:sdl-get-window-id (window:impeller-window backend)))))
        (queue-key backend sdl:+sdlk-return+ :window-id other)
        (queue-event backend sdl:+sdl-event-window-close-requested+
                     '(:struct sdl:sdl-window-event) :window-id other)
        (turn run)
        (ok (null (program-log program)) "its key is not ours")
        (ok (ui:ui-run-live-p run) "nor is its close button")))))

(deftest sends-that-race-the-close
  (let ((failures '()))
    (dotimes (round 10)
      (let* ((backend (window:make-impeller-backend :visible nil :width 400 :height 300))
             (run (ui:make-ui-run (label-program) backend))
             (sent 0) (done nil) (sender nil))
        (unwind-protect
             (progn
               (ui:ui-run-start run)
               (setf sender (bt:make-thread
                             (lambda ()
                               (handler-case
                                   (loop until done
                                         do (ui:backend-wake backend run)
                                            (incf sent))
                                 (error (condition) (push condition failures))))
                             :name "ui-backend-impeller/tests sender"))
               (wait-until (lambda () (plusp sent)))
               (ui:backend-wait backend run 0)
               (ui:backend-stop backend))
          (setf done t)
          (when sender (bt:join-thread sender))
          (ui:backend-stop backend))
        (unless (everything-gone-p backend) (push round failures))))
    (ok (null failures))))

;;; ---- secrets (ui-backend-impeller#1) ----

(defun secrets-program (text number)
  "Every node that shows a secret, TEXT or NUMBER, two beside each other."
  (let ((secret '(:secret t)))
    (flet ((row (key &rest nodes) (ui:stack nodes :direction :horizontal :key key)))
      (window-of
       (row "a" (ui:text text :a11y secret :key "text") (ui:badge text :a11y secret :key "badge")
            (ui:heading text :a11y secret :key "heading") (ui:text "after" :key "after"))
       (ui:code-block text :a11y secret :key "code")
       (ui:kv-list (list (cons "Key" text)) :a11y secret :key "pairs")
       (row "b" (ui:text-input "i" :label "Word" :value text :a11y secret :key "input")
            (ui:number-input "n" :label "Number" :value number :a11y secret :key "number"))
       (row "c" (ui:select-input "s" (list (cons "k" text)) :label "One of" :value "k"
                                                            :a11y secret :key "select")
            (ui:textarea "t" :label "Lines" :value text :rows 2 :a11y secret :key "area"))))))

(deftest-parametrize a-capture-tells-nothing-of-a-secret
    ((scheme) :ids ("light" "dark") (:light) (:dark))
  (flet ((pictures (text number)
           (with-session (run backend (secrets-program text number)
                              :scheme scheme :width 600 :height 500)
             (core:rendered-input run '(:key :chord "Tab"))
             (core:rendered-input run '(:key :chord "Shift+Tab"))
             (core:rendered-input run '(:key :chord "Ctrl+a"))
             (turn run)
             (flet ((standing ()
                      (list (core:rendered-draw-list run) (frames backend)
                            (core:rendered-text-selection run '("main" "b" "input"))
                            (core:rendered-scroll run '("main" "c" "area")))))
               (let* ((before (standing))
                      (pictures (loop for path in '(("main") ("main" "b" "input")
                                                    ("main" "c" "area") ("main" "a" "badge"))
                                      collect (ui:ui-capture path :run run))))
                 (ok (null (core:rendered-damage run)) "no damage")
                 (turn run)
                 (ok (equal before (standing)) "the screen, the frames and the scroll stay")
                 pictures)))))
    (ok (every #'same-picture-p
               (pictures "hunter2" "7")
               (pictures (format nil "~{~A~%~}" (loop repeat 9 collect "hunter2 and more"))
                         "1234567")))))
