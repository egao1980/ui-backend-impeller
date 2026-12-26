(in-package #:ui-backend-impeller/tests)

;;; Text input between SDL and the core: when it is on, where SDL is told the text is, and what comes
;;; back. The events are the test's own, in its own queue; the windows are hidden.

(deftest-parametrize the-events-of-an-input-method
    ((title event expected)
     ("a composition" '(:type :text-editing :window-id 1 :text "ni" :start 1 :length 2)
                      '(:composition :text "ni" :start 1 :length 2))
     ("its places are unknown" '(:type :text-editing :window-id 1 :text "ni" :start nil :length nil)
                               '(:composition :text "ni" :start nil :length nil))
     ("it ended" '(:type :text-editing :window-id 1 :text "" :start 0 :length 0)
                 '(:composition :text "" :start 0 :length 0))
     ("its candidates" '(:type :text-editing-candidates :window-id 1 :candidates ("a" "b")
                         :selected 0 :horizontal nil)
                       nil))
  (testing title
    (ok (equal (window:impeller-event event :scale 2) expected))))

(deftest text-input-follows-the-focus
  (with-session (run backend (field-program "ab"))
    (ok (equal (core:rendered-focus run) '("main" "b")))
    (ok (not (listening-p backend)) "off: a button has the focus")
    (focus-on run "x")
    (ok (listening-p backend))
    (focus-on run "b")
    (ok (not (listening-p backend)))))

(deftest-parametrize text-input-for-each-field
    ((title options on) ("a text" '() t) ("a secret" '(:a11y (:secret t)) t)
     ("read-only" '(:read-only t) nil))
  (testing title
    (with-session (run backend (apply #'field-program "ab" options))
      (focus-on run "x")
      (ok (eq (and (listening-p backend) t) on)))))

(deftest text-input-ends-with-the-window-focus
  (with-session (run backend (field-program "ab"))
    (focus-on run "x")
    (queue-window-event backend sdl:+sdl-event-window-focus-lost+)
    (turn run)
    (ok (not (listening-p backend)))
    (queue-window-event backend sdl:+sdl-event-window-focus-gained+)
    (turn run)
    (ok (listening-p backend))))

(deftest the-core-composes-and-the-system-lists
  (with-session (run backend (field-program ""))
    (ok (equal (sdl:sdl-get-hint "SDL_IME_IMPLEMENTED_UI") "composition"))))

(deftest-parametrize sdl-knows-where-the-caret-is
    ((scale) (1) (5/4) (2))
  (with-session (run backend (field-program "abc"))
    (flet ((right-p (when) (ok (equal (told-area backend) (area-of run backend)) when)))
      (core:rendered-input run (list :scale :scale scale))
      (turn run)
      (focus-on run "x")
      (right-p "the field has the focus")
      (let ((before (first (told-area backend))))
        (text-event run backend "wide")
        (right-p "typed")
        (ok (< before (first (told-area backend))) "it went with the caret"))
      (editing-event run backend "xyz" 3 0)
      (right-p "composed")
      (let ((end (first (told-area backend))))
        (editing-event run backend "xyz" 1 0)
        (right-p "inside a composition")
        (ok (< (first (told-area backend)) end)))
      (editing-event run backend "" 0 0)
      (core:rendered-input run (list :scale :scale (* 3/2 scale)))
      (turn run)
      (right-p "another scale: other coordinates for the same place in units"))))

(deftest a-key-and-its-text
  (with-session (run backend (field-program ""))
    (focus-on run "x")
    (queue-key backend sdl:+sdlk-a+)
    (text-event run backend "a")
    (ok (equal (field-text run) "a") "once")
    (text-event run backend "Привет")
    (text-event run backend (code-text #x1F468 #x200D #x1F469))
    (queue-key backend sdl:+sdlk-backspace+)
    (turn run)
    (ok (equal (field-text run) "aПривет"))))

(deftest a-composition-of-sdl
  (with-session (run backend (field-program "ab"))
    (focus-on run "x")
    (queue-key backend sdl:+sdlk-end+)
    (editing-event run backend "ni" 1 1)
    (ok (equal (core:rendered-composition run)
               (list :key-path +field+ :text "ni" :start 1 :length 1)))
    (ok (equal (field-text run) "ab"))
    (editing-event run backend "ni hao")
    (ok (equal (core:rendered-composition run)
               (list :key-path +field+ :text "ni hao" :start 6 :length 0))
        "with unknown places the caret is at the end")
    (testing "committed: an empty composition, then the text"
      (editing-event run backend "" 0 0)
      (text-event run backend (code-text #x4F60 #x597D))
      (ok (null (core:rendered-composition run)))
      (ok (equal (field-text run) (code-text #x61 #x62 #x4F60 #x597D)))
      (ok (equal (core:rendered-undo-counts run +field+) '(1 . 0))))
    (testing "given up"
      (editing-event run backend "x")
      (editing-event run backend "" 0 0)
      (editing-event run backend "" 0 0)
      (ok (null (core:rendered-composition run)))
      (ok (equal (field-text run) (code-text #x61 #x62 #x4F60 #x597D))))))

(deftest the-core-ends-a-composition-of-sdl
  (with-session (run backend (field-program "ab"))
    (focus-on run "x")
    (editing-event run backend "ni")
    (focus-on run "b")
    (ok (equal (field-text run) "niab") "it stands as it was")
    (ok (null (core:rendered-composition run)))
    (ok (not (listening-p backend)))
    (editing-event run backend "" 0 0)
    (ok (equal (field-text run) "niab") "what SDL answers is nothing")))

(deftest a-composition-is-seen
  (with-session (run backend (field-program ""))
    (focus-on run "x")
    (let ((scale (core:rendered-backend-scale backend))
          (empty (ui:ui-capture '("main") :run run)))
      (editing-event run backend "nnnn" 4 0)
      (destructuring-bind (x y width height) (core:rendered-caret-rectangle run +field+)
        (declare (ignore width))
        ;; between the caret before and the one now, the bottom unit of the line
        (let ((line (mapcar #'round (list (* scale 32) (* scale (+ y height -1))
                                          (* scale (- x 33)) scale)))
              (full (ui:ui-capture '("main") :run run)))
          (ok (apply #'ink-p empty :none line))
          (ok (apply #'ink-p full :some line) "it is underlined"))))))

(deftest a-composition-in-a-loop-that-waits
  (with-loop (run backend value (field-program "ab"))
    (on-ui (run) (ui:ui-act '("main" "x") :focus :run run))
    (ok (wait-until (lambda () (on-ui (run) (listening-p backend)))))
    (cffi:with-foreign-string (pointer (code-text #x4F60) :encoding :utf-8)
      (queue-event backend sdl:+sdl-event-text-editing+ '(:struct sdl:sdl-text-editing-event)
                   :text pointer :start 1 :length 0)
      (ok (wait-until (lambda () (on-ui (run) (core:rendered-composition run)))) "it woke the loop")
      (queue-event backend sdl:+sdl-event-text-input+ '(:struct sdl:sdl-text-input-event)
                   :text pointer)
      (ok (wait-until (lambda ()
                        (on-ui (run) (equal (field-text run) (code-text #x4F60 #x61 #x62)))))))))

(deftest the-end-while-one-composes
  (let ((kept nil))
    (with-session (run backend (field-program "ab"))
      (setf kept backend)
      (focus-on run "x")
      (editing-event run backend "ni")
      (ok (listening-p backend)))
    (ok (everything-gone-p kept)))
  (with-session (run backend (field-program "ab"))
    (ok (not (listening-p backend)) "the next window starts without")
    (ok (null (core:rendered-composition run)))))
