(in-package #:ui-backend-impeller)

;;; The OS window after the window node that is shown: title, limits, size, and showing it once.

;;; ---- the props of the window nodes, as the commits give them ----

(defun shown-node (session)
  "The handle of the window node shown, or NIL."
  (let* ((run (session-run session)) (path (core:rendered-window run)))
    (and path (ui:ui-handle run path))))

(defmethod ui:backend-create :after ((backend impeller-backend) handle node props)
  (note-change backend)
  (let ((session (backend-session backend)))
    (when (and session (typep node 'ui:window))
      (setf (gethash handle (session-nodes session)) (copy-alist props)))))

(defmethod ui:backend-set :before ((backend impeller-backend) handle prop value node)
  (declare (ignore node))
  (note-change backend)
  (let* ((session (backend-session backend))
         (props (and session (gethash handle (session-nodes session)))))
    (when props
      ;; a person's size is in the way of the program's: give the axis back to the program
      (when (and (member prop '(:width :height))
                 (not (equal value (cdr (assoc prop props))))
                 (eql handle (shown-node session)))
        (reinitialize-instance backend prop nil))
      (setf (gethash handle (session-nodes session))
            (acons prop value (remove prop props :key #'car))))))

(defmethod ui:backend-destroy :after ((backend impeller-backend) handle)
  (note-change backend)
  (let ((session (backend-session backend)))
    (when session (remhash handle (session-nodes session)))))

;;; ---- the window follows ----

(defun core-size (session)
  "The size of the window as the core has it now and its scale, (WIDTH HEIGHT SCALE), or NIL."
  (let* ((run (session-run session)) (path (core:rendered-window run))
         (rectangle (and path (core:rendered-rectangle run path))))
    (when rectangle
      (append (cddr rectangle)
              (list (core:rendered-backend-scale (ui:ui-run-backend run)))))))

(defun note-size (session width height)
  "The window has WIDTH by HEIGHT pixels, which a person gave it and the core knows by now."
  (setf (session-pixels session) (list width height)
        (session-own-pixels session) nil)
  (when (session-applied session)
    (setf (getf (session-applied session) :size) (core-size session))))

(defun note-pixels (session)
  "Look at the size of the window -> its width and height in pixels. An empty one is not kept: a
minimised window has one, and a capture needs the last there was."
  (multiple-value-bind (width height) (sdl3:window-size-in-pixels (session-window session))
    (when (and (plusp width) (plusp height))
      (setf (session-pixels session) (list width height)))
    (values width height)))

(defun in-coordinates (session units scale)
  "UNITS as pixels, rounded up, and those in SDL's coordinates, two values."
  (let ((pixels (ceiling (* units scale))))
    (values pixels (ceiling pixels (sdl3:window-pixel-density (session-window session))))))

(defun apply-size (session size)
  "Give the window SIZE, (WIDTH HEIGHT SCALE) of the core."
  (destructuring-bind (width height scale) size
    (multiple-value-bind (columns width) (in-coordinates session width scale)
      (multiple-value-bind (rows height) (in-coordinates session height scale)
        (when (and (plusp columns) (plusp rows))
          ;; before the call, inside which the event may come
          (setf (session-own-pixels session) (list columns rows))
          (sdl3:check-sdl3-call (sdl:sdl-set-window-size (session-window session) width height)
                                "SDL_SetWindowSize"))))))

(defun apply-limits (session least)
  "No window smaller than LEAST, (WIDTH HEIGHT SCALE); NIL for no limit on that side."
  (destructuring-bind (width height scale) least
    (flet ((limit (units) (if units (nth-value 1 (in-coordinates session units scale)) 0)))
      (sdl3:check-sdl3-call
       (sdl:sdl-set-window-minimum-size (session-window session) (limit width) (limit height))
       "SDL_SetWindowMinimumSize"))))

(defun apply-props (backend session)
  "Bring the window up to what the window node shown says. SDL is called only for what is not
what was applied last: a size a person gave the window stays."
  (let ((window (session-window session)) (node (shown-node session)) (size (core-size session)))
    (when (and node size)
      (let ((props (gethash node (session-nodes session))))
        (flet ((prop (name) (cdr (assoc name props)))
               (follow (name value function)
                 ;; :NONE is no value of any: the first time all are applied
                 (unless (equal value (getf (session-applied session) name :none))
                   (funcall function value)
                   (setf (getf (session-applied session) name) value))))
          (follow :title (or (prop :title) "")
                  (lambda (title)
                    (sdl3:check-sdl3-call (sdl:sdl-set-window-title window title)
                                          "SDL_SetWindowTitle")))
          (follow :resizable (and (prop :resizable) t)
                  (lambda (resizable)
                    (sdl3:check-sdl3-call (sdl:sdl-set-window-resizable window resizable)
                                          "SDL_SetWindowResizable")))
          (follow :least (list (prop :min-width) (prop :min-height) (third size))
                  (lambda (least) (apply-limits session least)))
          (follow :size size (lambda (size) (apply-size session size)))))
      (note-pixels session)
      (when (and (impeller-backend-visible-p backend) (not (session-shown-p session)))
        (sdl3:check-sdl3-call (sdl:sdl-show-window window) "SDL_ShowWindow")
        (setf (session-shown-p session) t)))))
