(in-package #:ui-backend-impeller/tests)

;;; Made with the window half of UI6: what the sealed cases about several windows and about drops do
;;; not ask.

(defun resources (backend &rest names)
  (loop for name in names collect (getf (window:impeller-backend-resources backend) name)))

(deftest every-window-can-go-and-come-back
  (let ((program (program (lambda (model)
                            (when (getf model :there t)
                              (list (ui:window (list (ui:text "t")) :key "w" :title "W")))))))
    (with-session (run backend program :windows :all)
      (let ((first (sdl:sdl-get-window-id (window:impeller-window backend '("w")))))
        (send run '(:set :there nil))
        (ok (null (window:impeller-window backend '("w"))))
        (ok (null (window:impeller-window backend)) "nothing shows")
        (ok (equal (resources backend :windows :targets :contexts :renderers) '(1 1 1 1))
            "one waits, for what draws")
        (ok (ui:ui-run-live-p run))
        (send run '(:set :there t))
        (ok (equal (resources backend :windows) '(1)))
        (ok (/= first (sdl:sdl-get-window-id (window:impeller-window backend '("w"))))
            "a used window is not used again")
        (ok (ui:ui-capture '("w") :run run))))))

(deftest a-node-that-is-replaced-gets-another-window
  (let ((program (program (lambda (model)
                            (list (ui:window (list (ui:text "t")) :key "a" :title "A")
                                  (ui:window (list (ui:text "t")) :key (getf model :key "b")
                                                                  :title "B"))))))
    (with-session (run backend program :windows :all)
      (let ((a (window-id backend "a")))
        (send run '(:set :key "c"))
        (ok (null (window:impeller-window backend '("b"))))
        (ok (equal (title-of backend "c") "B"))
        (ok (= a (window-id backend "a")))
        (ok (equal (resources backend :windows :targets) '(2 2)))))))

(deftest the-focus-of-a-window-that-comes-later
  ;; the core tells the host of the text input inside the commit that brings the window
  (let ((program (program (lambda (model)
                            (list* (ui:window (list (ui:text "t")) :key "a" :title "A")
                                   (when (getf model :more)
                                     (list (ui:window (list (ui:text-input "f" :key "f"))
                                                      :key "b" :title "B"))))))))
    (with-session (run backend program :windows :all)
      (send run '(:set :more t))
      (ui:ui-act '("b" "f") :focus :run run)
      (turn run)
      (ok (sdl3:text-input-active-p (window:impeller-window backend '("b"))))
      (ok (not (sdl3:text-input-active-p (window:impeller-window backend '("a")))))
      (send run '(:set :more nil))
      (ok (equal (resources backend :windows) '(1))))))

(deftest a-new-scale-sizes-the-window
  ;; X11 answers later than the call returns
  (with-session (run backend (sized-program) :width nil :height nil)
    (let ((start (get-internal-real-time)) (sizes (list (window-size backend))))
      (core:rendered-input run '(:scale :scale 5/4))
      (ok (wait-until (lambda ()
                        (turn run)
                        (pushnew (window-size backend) sizes :test #'equal)
                        (equal (window-size backend) '(400 300)))
                      5))
      (format t "~&sizes ~S after ~,3F s~%" (reverse sizes)
              (/ (- (get-internal-real-time) start) (float internal-time-units-per-second))))))

(deftest a-person-sizes-one-of-two-windows
  ;; on Windows the watch draws inside the call, as while an edge is dragged
  (with-windows (run backend program)
    (send run '(:set :gone "two"))
    (sdl3:check-sdl3-call (sdl:sdl-set-window-size (window:impeller-window backend '("one"))
                                                   300 200)
                          "SDL_SetWindowSize")
    (sdl:sdl-sync-window (window:impeller-window backend '("one")))
    (turn run)
    (let ((one (pixels-of backend "one")))
      (send run '(:set :gone nil))
      (ok (equal (pixels-of backend "one") one))
      (ok (not (equal (pixels-of backend "two") one)) "a new window has the size it was made with")
      (ok (equal (picture-size (ui:ui-capture '("two") :run run)) (pixels-of backend "two"))))))

(deftest several-texts-are-one-drop
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:textarea "f" :key "f" :value (getf model :v "")
                                                              :on-change '(:set :v)))
                                       :key "main" :title "T")))))
    (with-session (run backend program)
      (let ((strings (mapcar (lambda (text) (cffi:foreign-string-alloc text :encoding :utf-8))
                             '("one" "two")))
            (at (destructuring-bind (x y width height) (core:rendered-rectangle run '("main" "f"))
                  (let ((scale (/ (core:rendered-backend-scale backend)
                                  (sdl3:window-pixel-density (window:impeller-window backend)))))
                    (list :x (float (* scale (+ x (/ width 2))) 1.0)
                          :y (float (* scale (+ y (/ height 2))) 1.0))))))
        (flet ((queue (type &rest slots)
                 (apply #'queue-event backend type '(:struct sdl:sdl-drop-event)
                        (append slots at))))
          (unwind-protect
               (progn
                 (queue sdl:+sdl-event-drop-begin+)
                 (dolist (string strings) (queue sdl:+sdl-event-drop-text+ :data string))
                 (turn run)
                 (ok (null (program-log program)) "it is not at its end")
                 (queue sdl:+sdl-event-drop-complete+)
                 (turn run))
            (mapc #'cffi:foreign-string-free strings)))
        (ok (equal (program-log program) (list (list :set :v (format nil "one~%two")))))))))
