(in-package #:ui-backend-impeller/tests)

;;; Pictures read back from the renderer: the gallery, light and dark; parts of a window; glyphs.

(defun call-with-placeholders (thunk)
  "What the backend refuses (the tray, a drawing view) is shown as a text."
  (handler-bind ((ui:ui-unsupported-node
                   (lambda (c) (invoke-restart (find-restart 'ui:use-placeholder c)))))
    (funcall thunk)))

(defun script-step (run step)
  "One step of a gallery agent script. A node that is not there or disabled is passed over."
  (destructuring-bind (op &rest arguments) step
    (ecase op
      (:act
       (destructuring-bind (key-path action &optional (value nil value-p)) arguments
         (handler-bind ((ui:ui-not-actionable
                          (lambda (c) (invoke-restart (find-restart 'ui:skip-action c)))))
           (if value-p
               (ui:ui-act key-path action :value value :run run)
               (ui:ui-act key-path action :run run)))))
      (:fire
       (destructuring-bind (key-path event &rest payload) arguments
         (apply #'ui:ui-dispatch run (if key-path (ui:ui-handle run key-path) 0) event payload)))
      ;; the clock is the real one: a script's seconds are not waited for
      (:advance nil))))

(defun gallery-pictures (name scheme)
  "The window of the gallery program NAME at the start and after each step of its script, and the
window's size in pixels."
  (call-with-placeholders
   (lambda ()
     (with-session (run backend (gallery:gallery-program name) :scheme scheme :width 800 :height 600)
       (flet ((picture () (ui:ui-capture (core:rendered-window run) :run run)))
         (let ((first (picture)))
           (values (cons first (loop for step in (gallery:gallery-agent-script name)
                                     while (ui:ui-run-live-p run)
                                     do (script-step run step)
                                        (turn run)
                                     when (and (ui:ui-run-live-p run) (core:rendered-window run))
                                       collect (picture)))
                   (window-size backend))))))))

(deftest-parametrize a-gallery-program-is-drawn
    ((name)
     (:counter) (:form) (:todo) (:browser) (:windows) (:clock) (:unlabelled) (:catalog)
     (:vocabulary) (:selection))
  (testing (string-downcase name)
    (multiple-value-bind (light size) (gallery-pictures name :light)
      (let ((dark (gallery-pictures name :dark)))
        (ok (every (lambda (picture) (equal (picture-size picture) size)) light)
            "of the window's size in pixels")
        ;; a background alone is one colour; antialiased text alone gives more than eight
        (let ((few (if (eq name :unlabelled) 1 8))) ; three empty fields and no text: their edges are there
          (ok (every (lambda (picture) (> (colors picture) few)) (append light dark)) "not blank"))
        (ok (= (length light) (length dark)))
        (ok (notany #'same-picture-p light dark) "light and dark differ")))))

(deftest the-gallery-is-all-there
  (ok (equal (gallery:gallery-names :all t)
             '(:counter :form :todo :browser :windows :clock :unlabelled :catalog))
      "a new program needs a row above"))

(defun in-pixel-box (backend rectangle)
  "RECTANGLE, units, as the whole pixels it touches: X, Y, WIDTH, HEIGHT."
  (destructuring-bind (x y width height) rectangle
    (let* ((scale (core:rendered-backend-scale backend))
           (left (floor (* x scale))) (top (floor (* y scale))))
      (list left top (- (ceiling (* (+ x width) scale)) left)
            (- (ceiling (* (+ y height) scale)) top)))))

(deftest a-part-of-the-window
  (with-session (run backend (label-program))
    (let ((whole (ui:ui-capture '("main") :run run))
          (button (ui:ui-capture '("main" "go") :run run)))
      (ok (typep whole 'image:image))
      (ok (equal (picture-size whole) (window-size backend)))
      (destructuring-bind (x y width height)
          (in-pixel-box backend (core:rendered-rectangle run '("main" "go")))
        (ok (equal (picture-size button) (list width height)))
        (ok (loop for row below height
                  always (loop for column below width
                               always (equal (multiple-value-list (pixel button column row))
                                             (multiple-value-list
                                              (pixel whole (+ x column) (+ y row))))))
            "it is the same picture, cut out")))))

(deftest a-node-out-of-view
  (let ((program (window-of (ui:scroll (loop for i below 60
                                             collect (ui:text (format nil "line ~D" i)
                                                              :key (format nil "l~D" i)))
                                       :key "lines"))))
    (with-session (run backend program)
      (testing "nothing of it shows"
        (let ((condition (handler-case (ui:ui-capture '("main" "lines" "l59") :run run)
                           (ui:ui-not-actionable (condition) condition))))
          (ok (typep condition 'ui:ui-not-actionable))
          (ok (eq (ui:ui-error-reason condition) :hidden))))
      (testing "half of a line"
        (let ((line '("main" "lines" "l0")))
          (destructuring-bind (x y width height) (core:rendered-rectangle run line)
            (let ((half (floor height 2)))
              (core:rendered-input run (list :wheel :x (+ x 5) :y (+ y 5) :dy half))
              (turn run)
              (ok (equal (second (core:rendered-rectangle run line)) (- y half)))
              (ok (equal (picture-size (ui:ui-capture line :run run))
                         (cddr (in-pixel-box backend (list x y width (- height half)))))))))))))

(deftest a-node-that-is-not-there
  (with-session (run backend (label-program))
    ;; ui-protocol answers these before the backend is asked; NIL names no node
    (dolist (key-path '(("main" "nobody") ()))
      (let ((condition (handler-case (ui:ui-capture key-path :run run)
                         (ui:ui-not-actionable (condition) condition))))
        (ok (eq (ui:ui-error-reason condition) :missing))))))

(deftest glyphs-are-drawn
  (flet ((picture (text)
           (with-session (run backend (window-of (ui:text text :key "text")))
             (values (ui:ui-capture '("main") :run run)
                     (in-pixel-box backend (core:rendered-rectangle run '("main" "text")))))))
    (multiple-value-bind (image box) (picture "SOSO")
      (destructuring-bind (x y width height) box
        (ok (ink-p image :some x y width height) "ink in the text's box")
        (ok (ink-p image :none 0 0 (image:image-width image) y) "none above it")
        (ok (ink-p image :none 0 y x height) "nor before it")
        (ok (ink-p image :none (- (+ x width) (floor width 4)) y (floor width 4) height)
            "four letters do not fill the line")
        ;; a renderer that draws a box in place of each glyph has straight edges only
        (ok (> (colors image) 8) "round shapes have antialiased edges")
        (ok (not (same-picture-p image (picture "OSOS"))) "each letter has its own shape"))
      (ok (same-picture-p image (picture "SOSO")) "the same text, the same pixels"))))

(deftest a-secret-is-not-in-the-picture
  (flet ((picture (value secret)
           (with-session (run backend
                              (window-of (ui:text-input "word" :key "word" :value value
                                                        :a11y (when secret '(:secret t)))))
             (ui:ui-capture '("main") :run run))))
    (let ((secret (picture "hunter2" t)))
      (ok (same-picture-p secret (picture "abcdefg" t)) "any seven characters look alike")
      (ok (not (same-picture-p secret (picture "hunter2" nil)))))))
