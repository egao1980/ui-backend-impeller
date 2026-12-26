(in-package #:ui-backend-impeller/tests)

;;; IMPELLER-EVENT: an event of cl-stack-sdl3, a plist, to one of the core's, or NIL. A pure
;;; function: no window, no SDL call.

(defun key (key &rest slots)
  (list* :type :key-down :window-id 1 :key key :down t (append slots '(:mod 0 :repeat nil))))

(defun button (button &rest slots)
  (list* :type :mouse-button-down :window-id 1 :button button :down t
         (append slots '(:x 10.0 :y 20.0 :clicks 1 :mod 0))))

(defun wheel (x y &rest slots)
  (list* :type :mouse-wheel :window-id 1 :x x :y y
         (append slots '(:direction 0 :mouse-x 10.0 :mouse-y 20.0 :mod 0))))

(defun window-event (event &optional (data1 0) (data2 0))
  (list :type :window :event event :window-id 1 :data1 data1 :data2 data2))

(defun plain (event)
  "EVENT with its keys in one order and without those that say what the core assumes anyway."
  (when event
    (let ((defaults '(:action :press :clicks 1 :dx 0 :dy 0 :modifiers nil)) (keys '()))
      (loop for (key value) on (rest event) by #'cddr
            for value* = (if (and (listp value) (eq key :modifiers))
                             (sort (copy-list value) #'string<)
                             value)
            unless (equalp value* (getf defaults key '#:none))
              do (push (list key value*) keys))
      (cons (first event) (sort keys #'string< :key #'first)))))

(defun gives-p (sdl-event expected &rest options)
  (equalp (plain (apply #'window:impeller-event sdl-event options)) (plain expected)))

(deftest-parametrize a-key
    ((key slots chord)
     (sdl:+sdlk-a+ '() "a")
     (sdl:+sdlk-a+ (list :mod sdl:+sdl-kmod-lctrl+) "Ctrl+a")
     (sdl:+sdlk-a+ (list :mod sdl:+sdl-kmod-rctrl+) "Ctrl+a")
     (sdl:+sdlk-q+ (list :mod sdl:+sdl-kmod-lgui+) "Meta+q")
     (sdl:+sdlk-f4+ (list :mod sdl:+sdl-kmod-lalt+) "Alt+F4")
     (sdl:+sdlk-z+ (list :mod (logior sdl:+sdl-kmod-lctrl+ sdl:+sdl-kmod-lshift+) :character #\Z)
                   "Ctrl+Shift+z")
     ;; a letter keeps its Shift; any other character is what the layout makes of it
     (sdl:+sdlk-a+ (list :mod sdl:+sdl-kmod-rshift+ :character #\A) "Shift+a")
     (sdl:+sdlk-1+ (list :mod sdl:+sdl-kmod-lshift+ :character #\!) "!")
     (sdl:+sdlk-1+ (list :mod (logior sdl:+sdl-kmod-lctrl+ sdl:+sdl-kmod-lshift+) :character #\!)
                   "Ctrl+!")
     (sdl:+sdlk-equals+ (list :mod sdl:+sdl-kmod-lshift+ :character #\+) "Plus")
     (sdl:+sdlk-plus+ (list :mod sdl:+sdl-kmod-lctrl+) "Ctrl+Plus")
     (sdl:+sdlk-minus+ '() "-")
     ;; the lock keys are no modifiers of a chord
     (sdl:+sdlk-a+ (list :mod (logior sdl:+sdl-kmod-caps+ sdl:+sdl-kmod-num+)) "a")
     ;; other layouts: the key's own name
     (1078 '() "ж")
     (1078 (list :mod sdl:+sdl-kmod-lctrl+) "Ctrl+ж")
     (233 '() "é")
     (sdl:+sdlk-space+ '() "Space")
     (sdl:+sdlk-space+ (list :mod sdl:+sdl-kmod-lshift+ :character #\Space) "Shift+Space")
     (sdl:+sdlk-return+ '() "Enter")
     (sdl:+sdlk-escape+ '() "Escape")
     (sdl:+sdlk-backspace+ '() "Backspace")
     (sdl:+sdlk-tab+ '() "Tab")
     (sdl:+sdlk-tab+ (list :mod sdl:+sdl-kmod-lshift+) "Shift+Tab")
     (sdl:+sdlk-delete+ '() "Delete")
     (sdl:+sdlk-insert+ '() "Insert")
     (sdl:+sdlk-home+ '() "Home")
     (sdl:+sdlk-end+ '() "End")
     (sdl:+sdlk-pageup+ '() "PageUp")
     (sdl:+sdlk-pagedown+ '() "PageDown")
     (sdl:+sdlk-up+ '() "ArrowUp")
     (sdl:+sdlk-down+ '() "ArrowDown")
     (sdl:+sdlk-left+ '() "ArrowLeft")
     (sdl:+sdlk-right+ (list :mod (logior sdl:+sdl-kmod-lctrl+ sdl:+sdl-kmod-lshift+))
                       "Ctrl+Shift+ArrowRight")
     (sdl:+sdlk-f1+ '() "F1")
     (sdl:+sdlk-f10+ (list :mod sdl:+sdl-kmod-lshift+) "Shift+F10")
     (sdl:+sdlk-f12+ '() "F12")
     ;; the keypad: characters with Num Lock, the keys beside them without
     (sdl:+sdlk-kp-enter+ '() "Enter")
     (sdl:+sdlk-kp-plus+ '() "Plus")
     (sdl:+sdlk-kp-divide+ '() "/")
     (sdl:+sdlk-kp-7+ (list :mod sdl:+sdl-kmod-num+) "7")
     (sdl:+sdlk-kp-7+ '() "Home")
     (sdl:+sdlk-kp-8+ '() "ArrowUp")
     (sdl:+sdlk-kp-period+ (list :mod sdl:+sdl-kmod-num+) ".")
     (sdl:+sdlk-kp-period+ '() "Delete"))
  (testing (format nil "~D ~S is ~S" key slots chord)
    (ok (gives-p (apply #'key key slots) (list :key :chord chord)))
    (ok (gives-p (apply #'key key :repeat t slots) (list :key :chord chord :action :repeat)))
    (ok (null (window:impeller-event (list* :type :key-up (cddr (apply #'key key slots))))))))

(deftest-parametrize a-key-without-a-chord
    ((title key slots)
     ("Shift alone" sdl:+sdlk-lshift+ (list :mod sdl:+sdl-kmod-lshift+))
     ("Ctrl alone" sdl:+sdlk-rctrl+ (list :mod sdl:+sdl-kmod-rctrl+))
     ("Caps Lock" sdl:+sdlk-capslock+ '())
     ("the menu key: canvas-protocol has no name for it" sdl:+sdlk-application+ '())
     ("F13" sdl:+sdlk-f13+ '())
     ("the middle of the keypad without Num Lock" sdl:+sdlk-kp-5+ '())
     ("AltGr: its character comes as text" sdl:+sdlk-q+ (list :mod sdl:+sdl-kmod-mode+))
     ("no key" 0 '()))
  (testing title
    (ok (null (window:impeller-event (apply #'key key slots))))))

(deftest-parametrize a-point-in-units
    ;; SDL's coordinates are the window's; there are DENSITY pixels in one and SCALE in a unit
    ((scale density x expected)
     (1 1 100.0 100)
     (5/4 1 100.0 80)
     (3/2 1 100.0 200/3)
     (2 1 100.5 201/4)
     (2 2 100.0 100))
  (testing (format nil "~A pixels a unit, ~A a coordinate" scale density)
    (flet ((gives (event expected)
             (ok (gives-p event expected :scale scale :density density))))
      (gives (list :type :mouse-motion :window-id 1 :state 0 :x x :y 0.0 :xrel 1.0 :yrel 0.0 :mod 0)
             (list :pointer-move :x expected :y 0))
      (gives (button 1 :x 0.0 :y x) (list :pointer-down :x 0 :y expected :button :left))
      (gives (wheel 0.0 1.0 :mouse-x x :mouse-y x)
             (list :wheel :x expected :y expected :dy -60)))))

(deftest-parametrize the-pointer
    ((title event expected)
     ("left" (button 1) '(:pointer-down :x 10 :y 20 :button :left))
     ("middle" (button 2) '(:pointer-down :x 10 :y 20 :button :middle))
     ("right" (button 3) '(:pointer-down :x 10 :y 20 :button :right))
     ("a fourth button" (button 4) nil)
     ("twice" (button 1 :clicks 2) '(:pointer-down :x 10 :y 20 :button :left :clicks 2))
     ("three times" (button 1 :clicks 3) '(:pointer-down :x 10 :y 20 :button :left :clicks 3))
     ("released" (list* :type :mouse-button-up (cddr (button 1)))
                 '(:pointer-up :x 10 :y 20 :button :left))
     ("released after a drag, no click counted"
      (list* :type :mouse-button-up (cddr (button 1 :clicks 0)))
      '(:pointer-up :x 10 :y 20 :button :left))
     ("with keys held"
      (button 1 :mod (logior sdl:+sdl-kmod-lshift+ sdl:+sdl-kmod-rctrl+ sdl:+sdl-kmod-caps+))
      '(:pointer-down :x 10 :y 20 :button :left :modifiers (:shift :control)))
     ("with the others" (button 1 :mod (logior sdl:+sdl-kmod-lalt+ sdl:+sdl-kmod-lgui+))
                        '(:pointer-down :x 10 :y 20 :button :left :modifiers (:alt :meta)))
     ("it left" (window-event :mouse-leave) '(:pointer-leave))
     ;; a notch is three lines of 20; SDL's Y is positive away from the person
     ("a notch away" (wheel 0.0 1.0) '(:wheel :x 10 :y 20 :dy -60))
     ("a notch near" (wheel 0.0 -1.0) '(:wheel :x 10 :y 20 :dy 60))
     ("part of a notch" (wheel 0.0 -0.25) '(:wheel :x 10 :y 20 :dy 15))
     ("to the right" (wheel 1.0 0.0) '(:wheel :x 10 :y 20 :dx 60))
     ("flipped: the amounts are already the person's choice"
      (wheel 0.0 1.0 :direction sdl:+sdl-mousewheel-flipped+) '(:wheel :x 10 :y 20 :dy -60))
     ("no movement" (wheel 0.0 0.0) nil))
  (testing title
    (ok (gives-p event expected))))

(deftest-parametrize the-window-and-the-rest
    ((title event expected)
     ("text" '(:type :text-input :window-id 1 :text "Привет") '(:text :text "Привет"))
     ("no text" '(:type :text-input :window-id 1 :text "") nil)
     ("focus" (window-event :focus-gained) '(:window-focus :focused t))
     ("focus lost" (window-event :focus-lost) '(:window-focus :focused nil))
     ("close" (window-event :close-requested) '(:close))
     ("size in pixels" (window-event :pixel-size-changed 800 600) '(:resize :width 400 :height 300))
     ("size in SDL's units: the pixels follow" (window-event :resized 800 600) nil)
     ("no size" (window-event :pixel-size-changed 0 0) nil)
     ("scale" (window-event :display-scale-changed) '(:scale :scale 2))
     ("minimised" (window-event :minimized) nil)
     ("restored" (window-event :restored) nil)
     ("exposed" (window-event :exposed) nil)
     ("dark" '(:type :system-theme-changed :theme :dark) '(:appearance :appearance :dark))
     ("light" '(:type :system-theme-changed :theme :light) '(:appearance :appearance :light))
     ("no known theme" '(:type :system-theme-changed :theme nil) nil)
     ;; SDL sends it after the close of the last window; the program decides about a close
     ("quit" '(:type :quit) nil)
     ("a user event" '(:type :user :code 0 :window-id 0) nil)
     ("what cl-stack-sdl3 does not know" '(:type :unknown :code 2304) nil))
  (testing title
    (ok (gives-p event expected :scale 2))))

(deftest-parametrize a-size-in-units
    ((scale expected)
     (1 '(:resize :width 1200 :height 900))
     (5/4 '(:resize :width 960 :height 720))
     (3/2 '(:resize :width 800 :height 600))
     (2 '(:resize :width 600 :height 450)))
  (testing (format nil "~A pixels a unit" scale)
    ;; it counts pixels already: the density has no part in it
    (ok (gives-p (window-event :pixel-size-changed 1200 900) expected :scale scale :density 2))))

(deftest numbers-are-exact
  (let ((event (window:impeller-event (button 1 :x 100.5 :y 0.25) :scale 3/2)))
    (ok (eql (getf (rest event) :x) 67))
    (ok (eql (getf (rest event) :y) 1/6))))

(deftest the-core-takes-every-answer
  (let* ((backend (core:make-rendered-backend :width 400 :height 300))
         (run (ui:make-ui-run (label-program) backend))
         (events (remove nil (mapcar #'window:impeller-event
                                     (list (key sdl:+sdlk-tab+) (key sdl:+sdlk-kp-7+) (button 1)
                                           (button 3 :clicks 0) (wheel 1.0 1.0)
                                           '(:type :text-input :window-id 1 :text "a")
                                           '(:type :system-theme-changed :theme :dark)
                                           (window-event :mouse-leave)
                                           (window-event :focus-lost)
                                           (window-event :pixel-size-changed 500 300)
                                           (window-event :display-scale-changed))))))
    (ui:ui-run-start run)
    (ok (= (length events) 11))
    (dolist (event events)
      (ok (listp (core:rendered-input run event)) (prin1-to-string event)))))

(deftest-parametrize a-malformed-call
    ((event options)
     (42 '())
     ((window-event :exposed) '(:scale 0))
     ((window-event :exposed) '(:density -1)))
  (ok (signals (apply #'window:impeller-event event options) 'type-error)))
