(in-package #:ui-backend-impeller/tests)

;;; What holds on every platform, and the one thing that differs: what draws.

(deftest what-the-window-draws-with
  (with-session (run backend (label-program))
    (let ((resources (window:impeller-backend-resources backend)))
      #+darwin (ok (window-flag-p backend sdl:+sdl-window-metal+))
      #-darwin (ok (window-flag-p backend sdl:+sdl-window-opengl+))
      (ok (eql (getf resources :gl-contexts) #+darwin 0 #-darwin 1))
      (ok (eql (getf resources :targets) 1) "what a frame is drawn into: a layer or a framebuffer")
      (ok (eql (getf resources :contexts) 1)))))

(deftest a-window-high-density-pixels
  ;; pixels of a unit = pixels of SDL's coordinate x SDL's coordinates of a unit
  (with-session (run backend (label-program))
    (let ((window (window:impeller-window backend)))
      (ok (plusp (sdl3:window-pixel-density window)))
      (ok (equal (window-size backend)
                 (loop for units in '(400 300)
                       collect (ceiling (* units (core:rendered-backend-scale backend))))))
      (ok (equal (picture-size (ui:ui-capture '("main") :run run)) (window-size backend))
          "a picture has the window's pixels"))))

(deftest a-hidden-window-draws
  ;; no drawable and no compositor may be needed for it
  (with-session (run backend (label-program))
    (let ((frames (frames backend)))
      (send run '(:set :label "two"))
      (ok (= 1 (- (frames backend) frames)))
      (ok (> (colors (ui:ui-capture '("main") :run run)) 8)))))

(deftest the-thread-of-the-window
  (let ((backend (window:make-impeller-backend :visible nil)))
    (ok (eq (and (ui:backend-requires-main-thread-p backend) t) #+darwin t #-darwin nil))))
