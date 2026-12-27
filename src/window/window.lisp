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
                 (not (equal value (cdr (assoc prop props)))))
        (let ((window (if (session-many-p session)
                          (find handle (session-windows session) :key #'window-node)
                          (first (session-windows session)))))
          (when window
            (in-window (session window)
              (when (eql handle (shown-node session))
                (reinitialize-instance backend prop nil))))))
      (setf (gethash handle (session-nodes session))
            (acons prop value (remove prop props :key #'car))))))

(defmethod ui:backend-destroy :after ((backend impeller-backend) handle)
  (note-change backend)
  (let ((session (backend-session backend)))
    (when session
      (remhash handle (session-nodes session))
      (let ((window (find handle (session-windows session) :key #'window-node)))
        ;; another node may come to its place in the same commit; that is another window
        (when window (setf (window-path window) nil))))))

;;; ---- a window for every window node ----

(defun waiting-window-p (window)
  "True for a window that no node had yet. One that had a node is not used again: it was shown, it
has a person's size, and a client may have its tree."
  (and (null (window-path window)) (null (window-node window))))

(defun make-missing-windows (backend session)
  "A window for each window node that is going to show. Before the commit: in it the core tells the
host of the new ones already."
  (dolist (path (core:rendered-windows (session-run session)))
    (unless (window-at session path)
      (setf (window-path (or (find-if #'waiting-window-p (session-windows session))
                             (open-window backend session)))
            path))))

(defun free-old-windows (backend session)
  "After the commit: free the windows whose nodes do not show any more, and put the others in the
order of the tree."
  (let* ((run (session-run session)) (paths (core:rendered-windows run)))
    (flet ((place (window) (position (window-path window) paths :test #'equal)))
      (unless (or (some #'place (session-windows session))
                  (some #'waiting-window-p (session-windows session)))
        ;; what draws needs one, and the program may show its window again
        (open-window backend session))
      (dolist (window (session-windows session))
        (cond ((place window)
               (setf (window-node window) (ui:ui-handle run (window-path window))))
              ((not (waiting-window-p window))
               (close-window backend session window))))
      (setf (session-windows session)
            (sort (copy-list (session-windows session)) #'<
                  :key (lambda (window) (or (place window) (length paths))))))))

(defmethod ui:backend-commit :around ((backend impeller-backend))
  (let ((session (backend-session backend)))
    (if (and session (session-many-p session))
        (with-native-work
          (make-missing-windows backend session)
          (multiple-value-prog1 (call-next-method)
            (when (eq session (backend-session backend))
              (free-old-windows backend session))))
        (call-next-method))))

;;; ---- the window follows ----

(defun core-size (session)
  "The size of the window as the core has it now and its scale, (WIDTH HEIGHT SCALE), or NIL."
  (let* ((run (session-run session)) (path (core:rendered-window run))
         (rectangle (and path (core:rendered-rectangle run path))))
    (when rectangle
      (append (cddr rectangle)
              (list (core:rendered-backend-scale (ui:ui-run-backend run)))))))

(defun note-size (session window width height)
  "WINDOW has WIDTH by HEIGHT pixels, which a person gave it and the core knows by now. To be
called inside the window, as all below."
  (setf (window-pixels window) (list width height)
        (window-own-pixels window) nil)
  (when (window-applied window)
    (setf (getf (window-applied window) :size) (core-size session))))

(defun note-pixels (window)
  "Look at the size of WINDOW -> its width and height in pixels. An empty one is not kept: a
minimised window has one, and a capture needs the last there was."
  (multiple-value-bind (width height) (sdl3:window-size-in-pixels (window-pointer window))
    (when (and (plusp width) (plusp height))
      (setf (window-pixels window) (list width height)))
    (values width height)))

(defun in-coordinates (window units scale)
  "UNITS as pixels, rounded up, and those in SDL's coordinates, two values."
  (let ((pixels (ceiling (* units scale))))
    (values pixels (ceiling pixels (sdl3:window-pixel-density (window-pointer window))))))

(defun core-pixels (session window)
  "The size WINDOW has, or gets at the end of the turn, by what the core knows: (WIDTH HEIGHT) in
pixels, or NIL when the core has none. To be called inside the window."
  (let ((size (core-size session)))
    (when size
      (destructuring-bind (width height scale) size
        (let ((pixels (list (values (in-coordinates window width scale))
                            (values (in-coordinates window height scale)))))
          (and (every #'plusp pixels) pixels))))))

(defun apply-size (window size)
  "Give WINDOW the SIZE, (WIDTH HEIGHT SCALE) of the core."
  (destructuring-bind (width height scale) size
    (multiple-value-bind (columns width) (in-coordinates window width scale)
      (multiple-value-bind (rows height) (in-coordinates window height scale)
        (when (and (plusp columns) (plusp rows))
          ;; before the call, inside which the event may come
          (setf (window-own-pixels window) (list columns rows))
          (sdl3:check-sdl3-call (sdl:sdl-set-window-size (window-pointer window) width height)
                                "SDL_SetWindowSize"))))))

(defun own-size-p (window width height)
  "True when WIDTH by HEIGHT pixels are what this backend asked for last. SDL takes a size in its own
units, so it can be less than one of them more or less; where a unit is a pixel it is exact."
  (let ((own (window-own-pixels window))
        (density (sdl3:window-pixel-density (window-pointer window))))
    (flet ((near-p (asked got) (or (= asked got) (< (abs (- asked got)) density))))
      (and own (near-p (first own) width) (near-p (second own) height)))))

(defun apply-limits (window least)
  "WINDOW is not made smaller than LEAST, (WIDTH HEIGHT SCALE); NIL for no limit on that side."
  (destructuring-bind (width height scale) least
    (flet ((limit (units) (if units (nth-value 1 (in-coordinates window units scale)) 0)))
      (sdl3:check-sdl3-call
       (sdl:sdl-set-window-minimum-size (window-pointer window) (limit width) (limit height))
       "SDL_SetWindowMinimumSize"))))

(defun apply-props (session window)
  "Bring WINDOW up to what its window node says. SDL is called only for what is not what was applied
last: a size a person gave the window stays."
  (when (and (session-many-p session) (null (window-applied window)))
    ;; the core gives a new window the scale of the first, and it may be on another display
    (let ((scale (sdl3:window-display-scale (window-pointer window))) (run (session-run session)))
      (unless (= scale (core:rendered-backend-scale (ui:ui-run-backend run)))
        (core:rendered-input run (list :scale :scale (rational scale))))))
  (let ((pointer (window-pointer window)) (node (shown-node session)) (size (core-size session)))
    (when (and node size)
      (let ((props (gethash node (session-nodes session))))
        (flet ((prop (name) (cdr (assoc name props)))
               (follow (name value function)
                 ;; :NONE is no value of any: the first time all are applied
                 (unless (equal value (getf (window-applied window) name :none))
                   (funcall function value)
                   (setf (getf (window-applied window) name) value))))
          (follow :title (or (prop :title) "")
                  (lambda (title)
                    (sdl3:check-sdl3-call (sdl:sdl-set-window-title pointer title)
                                          "SDL_SetWindowTitle")))
          (follow :resizable (and (prop :resizable) t)
                  (lambda (resizable)
                    (sdl3:check-sdl3-call (sdl:sdl-set-window-resizable pointer resizable)
                                          "SDL_SetWindowResizable")))
          (follow :least (list (prop :min-width) (prop :min-height) (third size))
                  (lambda (least) (apply-limits window least)))
          (follow :size size (lambda (size) (apply-size window size)))))
      (note-pixels window))))

(defun show-window (backend window)
  "Show WINDOW when it has what its node says, unless it is shown already or BACKEND shows none."
  (when (and (impeller-backend-visible-p backend) (window-applied window)
             (not (window-shown-p window)))
    (sdl3:check-sdl3-call (sdl:sdl-show-window (window-pointer window)) "SDL_ShowWindow")
    (setf (window-shown-p window) t)))
