(in-package #:ui-backend-impeller)

;;; What the core asks of the window system, answered by SDL. With no session each method answers
;;; what the core's own host does: the core asks when the backend is made, too.

(defun host-session (host)
  (let ((backend (host-backend host)))
    (and backend (backend-session backend))))

(defun host-window (host)
  "The window the core calls HOST about: it is inside of it."
  (let ((session (host-session host)))
    (and session (meant-window session))))

(defmethod core:host-capabilities ((host impeller-host))
  (let* ((backend (host-backend host)) (session (host-session host)))
    (append (list :redraw :cursor :clipboard :appearance)
            (when (and backend (many-windows-p backend)) (list :windows))
            ;; a tray that shows has to follow the program, also when a second one was refused
            (when (and backend (impeller-backend-visible-p backend)
                       (or (null session) (session-trays session)
                           (not (session-no-tray-p session))))
              (list :tray)))))

(defmethod core:host-platform ((host impeller-host))
  #+darwin :apple
  #-darwin :other)

(defmethod core:host-scale-factor ((host impeller-host))
  "Asked at a start, when there is one window."
  (let ((session (host-session host)))
    (if session
        (sdl3:window-display-scale (window-pointer (first (session-windows session))))
        (call-next-method))))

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

(defun start-typing (window)
  "Start the text input that WINDOW has on, if any."
  (let ((typing (window-typing window)))
    (when typing
      (destructuring-bind (type multiline) typing
        (sdl3:start-text-input (window-pointer window) :type type :multiline multiline)))))

(defmethod core:host-set-text-input ((host impeller-host) type &key multiline)
  (let ((window (host-window host)))
    (when window
      (setf (window-typing window) (and type (list type multiline)))
      (with-native-work
        (if type
            (start-typing window)
            (sdl3:stop-text-input (window-pointer window)))))))

(defmethod core:host-cancel-composition ((host impeller-host))
  (let ((window (host-window host)))
    (when window
      (with-native-work
        (sdl3:clear-composition (window-pointer window))))))

(defmethod core:host-place-input-method ((host impeller-host) x y width height)
  (let ((window (host-window host)))
    (when window
      (with-native-work
        (let* ((pointer (window-pointer window))
               (coordinates (/ (rational (core:rendered-backend-scale (host-backend host)))
                               (sdl3:window-pixel-density pointer))))
          (flet ((place (units) (floor (* coordinates units)))
                 (size (units) (max 1 (ceiling (* coordinates units)))))
            (sdl3:set-text-input-area pointer (place x) (place y) (size width) (size height))))))))

(defmethod core:host-accessibility-changed ((host impeller-host))
  (let ((window (host-window host)))
    (when window
      (setf (bridge-owed (window-bridge window)) :now))))

(defmethod core:host-activate-window ((host impeller-host) key-path)
  "A window that nobody can see is not brought to a person. A minimised one is given back first."
  (let* ((session (host-session host))
         (window (and session (window-at session key-path))))
    (when (and window (window-shown-p window))
      (let ((pointer (window-pointer window)))
        (with-native-work
          (when (logtest (sdl:sdl-get-window-flags pointer) sdl:+sdl-window-minimized+)
            (sdl:sdl-restore-window pointer))
          (sdl:sdl-raise-window pointer))))))

(defmethod core:host-trays-changed ((host impeller-host))
  (let ((session (host-session host)))
    (when session
      (with-native-work
        (follow-trays (host-backend host) session)))))
