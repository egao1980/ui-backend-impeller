(in-package #:ui-backend-impeller)

;;; An event of cl-stack-sdl3, a plist, as an event of the core. Pure: the caller asks SDL for the
;;; scale and the density.

(defparameter +notch+ 60
  "The units a notch of the wheel scrolls: three text lines of 20.")

(defparameter +key-names+
  `((,sdl:+sdlk-return+ . "Enter") (,sdl:+sdlk-escape+ . "Escape")
    (,sdl:+sdlk-backspace+ . "Backspace") (,sdl:+sdlk-tab+ . "Tab") (,sdl:+sdlk-space+ . "Space")
    (,sdl:+sdlk-delete+ . "Delete") (,sdl:+sdlk-insert+ . "Insert")
    (,sdl:+sdlk-home+ . "Home") (,sdl:+sdlk-end+ . "End")
    (,sdl:+sdlk-pageup+ . "PageUp") (,sdl:+sdlk-pagedown+ . "PageDown")
    (,sdl:+sdlk-up+ . "ArrowUp") (,sdl:+sdlk-down+ . "ArrowDown")
    (,sdl:+sdlk-left+ . "ArrowLeft") (,sdl:+sdlk-right+ . "ArrowRight")
    (,sdl:+sdlk-f1+ . "F1") (,sdl:+sdlk-f2+ . "F2") (,sdl:+sdlk-f3+ . "F3")
    (,sdl:+sdlk-f4+ . "F4") (,sdl:+sdlk-f5+ . "F5") (,sdl:+sdlk-f6+ . "F6")
    (,sdl:+sdlk-f7+ . "F7") (,sdl:+sdlk-f8+ . "F8") (,sdl:+sdlk-f9+ . "F9")
    (,sdl:+sdlk-f10+ . "F10") (,sdl:+sdlk-f11+ . "F11") (,sdl:+sdlk-f12+ . "F12")
    (,sdl:+sdlk-kp-enter+ . "Enter"))
  "canvas-protocol's name of a key, by SDL's keycode. Shift stays on these.")

(defparameter +keypad-characters+
  `((,sdl:+sdlk-kp-divide+ . "/") (,sdl:+sdlk-kp-multiply+ . "*") (,sdl:+sdlk-kp-minus+ . "-")
    (,sdl:+sdlk-kp-plus+ . "Plus") (,sdl:+sdlk-kp-equals+ . "="))
  "The keys of the keypad that are one character whatever Num Lock says.")

(defparameter +keypad-keys+
  `((,sdl:+sdlk-kp-0+ "0" "Insert") (,sdl:+sdlk-kp-1+ "1" "End") (,sdl:+sdlk-kp-2+ "2" "ArrowDown")
    (,sdl:+sdlk-kp-3+ "3" "PageDown") (,sdl:+sdlk-kp-4+ "4" "ArrowLeft") (,sdl:+sdlk-kp-5+ "5" nil)
    (,sdl:+sdlk-kp-6+ "6" "ArrowRight") (,sdl:+sdlk-kp-7+ "7" "Home") (,sdl:+sdlk-kp-8+ "8" "ArrowUp")
    (,sdl:+sdlk-kp-9+ "9" "PageUp") (,sdl:+sdlk-kp-period+ "." "Delete"))
  "The keys of the keypad that are a character with Num Lock and another key without.")

(defun held-p (mod mask)
  (logtest mask mod))

(defun character-name (character)
  "What a chord calls CHARACTER."
  (if (eql character #\+) "Plus" (string character)))

(defun key-name (key mod character)
  "What a chord calls the key KEY, an SDL keycode, or NIL; and whether Shift stays beside it.
CHARACTER is what the keyboard layout gives with the modifiers MOD held, or NIL."
  (let ((name (cdr (assoc key +key-names+)))
        (keypad-character (cdr (assoc key +keypad-characters+)))
        (keypad-key (rest (assoc key +keypad-keys+)))
        (own (when (and (< 32 key char-code-limit) (graphic-char-p (code-char key)))
               (code-char key))))
    (cond (name (values name t))
          (keypad-character (values keypad-character nil))
          (keypad-key (if (held-p mod sdl:+sdl-kmod-num+)
                          (values (first keypad-key) nil)
                          (values (second keypad-key) t)))
          ((null own) nil)
          ((both-case-p own) (values (string (char-downcase own)) t))
          ;; Shift is used up: with 1 it is !, and canvas-protocol has no Shift+1
          ((held-p mod sdl:+sdl-kmod-shift+)
           (values (and character (character-name character)) nil))
          (t (values (character-name own) nil)))))

(defun chord (key mod character)
  "The chord of a key event in canvas-protocol's spelling, or NIL when it has none."
  ;; AltGr makes a character, and that comes as text
  (unless (held-p mod sdl:+sdl-kmod-mode+)
    (multiple-value-bind (name shift-stays-p) (key-name key mod character)
      (when name
        (canvas:key-chord-p
         (format nil "~:[~;Ctrl+~]~:[~;Alt+~]~:[~;Shift+~]~:[~;Meta+~]~A"
                 (held-p mod sdl:+sdl-kmod-ctrl+)
                 (held-p mod sdl:+sdl-kmod-alt+)
                 (and shift-stays-p (held-p mod sdl:+sdl-kmod-shift+))
                 (held-p mod sdl:+sdl-kmod-gui+)
                 name))))))

(defun modifiers (mod)
  "The modifiers of a pointer event."
  (loop for (name mask) in `((:control ,sdl:+sdl-kmod-ctrl+) (:shift ,sdl:+sdl-kmod-shift+)
                             (:alt ,sdl:+sdl-kmod-alt+) (:meta ,sdl:+sdl-kmod-gui+))
        when (held-p mod mask)
          collect name))

(defun key-event (event)
  (destructuring-bind (&key key (mod 0) character repeat &allow-other-keys) event
    (let ((chord (chord key mod character)))
      (when chord
        (list :key :chord chord :action (if repeat :repeat :press))))))

(defun button-event (name event units)
  (destructuring-bind (&key button x y (clicks 1) (mod 0) &allow-other-keys) event
    (let ((side (case button (1 :left) (2 :middle) (3 :right))))
      (when side
        (list name :x (funcall units x) :y (funcall units y) :button side
                   :clicks (max 1 (min 3 clicks)) :modifiers (modifiers mod))))))

(defun wheel-event (event units)
  (destructuring-bind (&key x y mouse-x mouse-y (mod 0) &allow-other-keys) event
    ;; SDL's Y is positive away from the person, who then wants to see what is further up
    (let ((dx (* +notch+ (rational x))) (dy (* -1 +notch+ (rational y))))
      (unless (and (zerop dx) (zerop dy))
        (list :wheel :x (funcall units mouse-x) :y (funcall units mouse-y)
                     :dx dx :dy dy :modifiers (modifiers mod))))))

(defun window-event (event scale)
  (destructuring-bind (&key event data1 data2 &allow-other-keys) event
    (case event
      (:mouse-leave (list :pointer-leave))
      (:focus-gained (list :window-focus :focused t))
      (:focus-lost (list :window-focus :focused nil))
      (:close-requested (list :close))
      ;; pixels already: the density has no part in it
      (:pixel-size-changed (when (and (plusp data1) (plusp data2))
                             (list :resize :width (/ data1 scale) :height (/ data2 scale))))
      (:display-scale-changed (list :scale :scale scale)))))

(defun in-units (coordinate scale density)
  "SDL's COORDINATE in units, a rational. SCALE and DENSITY as for IMPELLER-EVENT."
  (/ (* (rational coordinate) (rational density)) (rational scale)))

(defun impeller-event (event &key (scale 1) (density 1))
  "EVENT, a plist as CL-STACK-SDL3:POLL-EVENT gives it, as an event for
UI-BACKEND-RENDERED:RENDERED-INPUT, or NIL when the core has no use for it. SCALE is the pixels
of a unit, DENSITY the pixels of one of SDL's coordinates: a place is coordinate x DENSITY /
SCALE, a rational. For :DISPLAY-SCALE-CHANGED, which carries no scale, SCALE is the new one.
Pure: no window is needed and SDL is not asked. An EVENT that is no list, and a SCALE or DENSITY
not greater than 0, are a TYPE-ERROR."
  (check-type event list)
  (check-type scale (real (0)))
  (check-type density (real (0)))
  (let ((scale (rational scale)) (density (rational density)))
    (flet ((units (coordinate)
             (in-units coordinate scale density)))
      (case (getf event :type)
        (:key-down (key-event event))
        (:text-input (let ((text (getf event :text)))
                       (when (plusp (length text)) (list :text :text text))))
        ;; its candidates are the system's to show
        (:text-editing (list :composition :text (getf event :text)
                             :start (getf event :start)
                             :length (getf event :length)))
        (:mouse-motion (list :pointer-move :x (units (getf event :x)) :y (units (getf event :y))
                                           :modifiers (modifiers (getf event :mod 0))))
        (:mouse-button-down (button-event :pointer-down event #'units))
        (:mouse-button-up (button-event :pointer-up event #'units))
        (:mouse-wheel (wheel-event event #'units))
        (:window (window-event event scale))
        (:system-theme-changed (let ((theme (getf event :theme)))
                                 (when (member theme '(:light :dark))
                                   (list :appearance :appearance theme))))))))
