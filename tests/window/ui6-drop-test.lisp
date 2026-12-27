(in-package #:ui-backend-impeller/tests)

;;; Files and text from the desktop. The tests queue SDL's events: nobody drags.

(defun drop-program ()
  (program (lambda (model)
             (ui:window (list (ui:text-input "f" :key "f" :value (getf model :v "")
                                                 :on-change '(:set :v)))
                        :key "main" :title "T" :on-drop :dropped))))

(defun queue-drop (backend run x y files text)
  "What SDL queues when FILES or TEXT are dropped at X, Y, units; and the turn that takes it."
  (let* ((scale (/ (core:rendered-backend-scale backend)
                   (sdl3:window-pixel-density (window:impeller-window backend))))
         (at (list :x (float (* scale x) 1.0) :y (float (* scale y) 1.0)))
         (strings (mapcar (lambda (string) (cffi:foreign-string-alloc string :encoding :utf-8))
                          (or files (list text)))))
    (flet ((queue (type &rest slots)
             (apply #'queue-event backend type '(:struct sdl:sdl-drop-event) (append slots at))))
      (unwind-protect
           (progn
             (queue sdl:+sdl-event-drop-begin+)
             (queue sdl:+sdl-event-drop-position+)
             (dolist (string strings)
               (queue (if files sdl:+sdl-event-drop-file+ sdl:+sdl-event-drop-text+)
                      :data string))
             (queue sdl:+sdl-event-drop-complete+)
             (turn run))
        (mapc #'cffi:foreign-string-free strings)))))

(deftest files-from-the-desktop
  (let ((program (drop-program)))
    (with-session (run backend program)
      (queue-drop backend run 200 200 '("C:/a.txt" "C:/é ✓.txt") nil)
      (ok (equal (program-log program) '((:dropped ("C:/a.txt" "C:/é ✓.txt"))))
          "one message for one drop")
      (queue-drop backend run 200 200 '("C:/b.txt") nil)
      (ok (equal (first (last (program-log program))) '(:dropped ("C:/b.txt")))
          "nothing of the drop before"))))

(deftest text-from-the-desktop
  (let ((program (drop-program)))
    (with-session (run backend program)
      (destructuring-bind (x y width height) (core:rendered-rectangle run '("main" "f"))
        (queue-drop backend run (+ x (/ width 2)) (+ y (/ height 2)) nil "héllo")
        (ok (equal (program-log program) '((:set :v "héllo"))))
        (queue-drop backend run (+ x (/ width 2)) (+ y height 40) nil "nowhere")
        (ok (= 1 (length (program-log program))))))))
