(in-package #:ui-backend-impeller)

;;; What the core asks of the window system, answered by SDL. With no session each method answers
;;; what the core's own host does: the core asks when the backend is made, too.

(defun host-session (host)
  (let ((backend (host-backend host)))
    (and backend (backend-session backend))))

(defmethod core:host-capabilities ((host impeller-host))
  (list :redraw :cursor :clipboard :appearance))

(defmethod core:host-platform ((host impeller-host))
  #+darwin :apple
  #-darwin :other)

(defmethod core:host-scale-factor ((host impeller-host))
  (let ((session (host-session host)))
    (if session (sdl3:window-display-scale (session-window session)) (call-next-method))))

(defmethod core:host-appearance ((host impeller-host))
  (or (and (host-session host) (sdl3:system-theme)) (call-next-method)))

(defmethod core:host-measurer ((host impeller-host))
  (let ((session (host-session host)))
    (if session (canvas:renderer-measurer (session-renderer session)) (call-next-method))))

(defmethod core:host-clipboard-text ((host impeller-host))
  (if (host-session host) (sdl3:clipboard-text) (call-next-method)))

(defmethod (setf core:host-clipboard-text) (text (host impeller-host))
  (if (host-session host) (setf (sdl3:clipboard-text) text) (call-next-method)))

;;; ---- cursors ----

(defun system-cursor (shape)
  "SDL's number of the system cursor for SHAPE, one of the core's five."
  (ecase shape
    (:default sdl:+sdl-system-cursor-default+)
    (:pointer sdl:+sdl-system-cursor-pointer+)
    (:text sdl:+sdl-system-cursor-text+)
    (:resize-horizontal sdl:+sdl-system-cursor-ew-resize+)
    (:resize-vertical sdl:+sdl-system-cursor-ns-resize+)))

(defun cursor-for (session shape)
  "The SDL_Cursor for SHAPE, made at its first use and SESSION's to free."
  (or (cdr (assoc shape (session-cursors session)))
      (let ((cursor (sdl3:check-sdl3-call (sdl:sdl-create-system-cursor (system-cursor shape))
                                          "SDL_CreateSystemCursor")))
        (push (cons shape cursor) (session-cursors session))
        cursor)))

(defmethod core:host-set-cursor ((host impeller-host) shape)
  (let ((session (host-session host)))
    (when session
      (with-native-work
        (sdl3:check-sdl3-call (sdl:sdl-set-cursor (cursor-for session shape)) "SDL_SetCursor")))))

;;; ---- text input ----

(defmethod core:host-set-text-input ((host impeller-host) type &key multiline)
  (let ((session (host-session host)))
    (when session
      (with-native-work
        (if type
            (sdl3:start-text-input (session-window session) :type type :multiline multiline)
            (sdl3:stop-text-input (session-window session)))))))

(defmethod core:host-cancel-composition ((host impeller-host))
  (let ((session (host-session host)))
    (when session
      (with-native-work
        (sdl3:clear-composition (session-window session))))))

(defmethod core:host-place-input-method ((host impeller-host) x y width height)
  (let ((session (host-session host)))
    (when session
      (with-native-work
        (let* ((window (session-window session))
               (coordinates (/ (rational (core:rendered-backend-scale (host-backend host)))
                               (sdl3:window-pixel-density window))))
          (flet ((place (units) (floor (* coordinates units)))
                 (size (units) (max 1 (ceiling (* coordinates units)))))
            (sdl3:set-text-input-area window (place x) (place y) (size width) (size height))))))))

(defmethod core:host-accessibility-changed ((host impeller-host))
  (let ((session (host-session host)))
    (when session
      (setf (bridge-owed (session-bridge session)) :now))))
