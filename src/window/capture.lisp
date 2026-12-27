(in-package #:ui-backend-impeller)

;;; A picture of a node, drawn anew from the draw list and not read from the screen: a hidden and
;;; a minimised window have one too.

(defun handle-path (run handle)
  "The key path of the node mounted at HANDLE, or NIL."
  (labels ((search-in (nodes prefix)
             (loop for (nil key nil children) in nodes
                   for path = (append prefix (list key))
                   when (if (eql (ui:ui-handle run path) handle) path (search-in children path))
                     return it)))
    (let ((window (core:rendered-window run)))
      (if (and window (eql (ui:ui-handle run window) handle))
          window
          (search-in (core:rendered-snapshot run) '())))))

(defun window-image (backend session)
  "The picture of the window in its size in pixels."
  (begin-drawing (session-graphics session) (session-window session))
  (destructuring-bind (width height) (session-pixels session)
    (let ((scale (core:rendered-backend-scale backend)))
      ;; exact quotients: times SCALE they are the pixels again
      (renderer:render-draw-list-image (session-renderer session)
                                       (core:rendered-draw-list (session-run session) nil t)
                                       (/ width scale) (/ height scale) :scale scale))))

(defun cut-out (image rectangle scale)
  "The whole pixels of IMAGE that RECTANGLE, units, touches; NIL when there are none."
  (destructuring-bind (x y width height) rectangle
    (let ((left (max 0 (floor (* x scale))))
          (top (max 0 (floor (* y scale))))
          (right (min (image:image-width image) (ceiling (* (+ x width) scale))))
          (bottom (min (image:image-height image) (ceiling (* (+ y height) scale)))))
      (when (and (< left right) (< top bottom))
        (image:crop-image image left top (- right left) (- bottom top))))))

(defmethod ui:backend-capture ((backend impeller-backend) handle)
  (let* ((session (backend-session backend))
         (run (if session (session-run session) ui:*ui*))
         (path (handle-path run handle))
         (rectangle (and session path (core:rendered-visible-rectangle run path t))))
    (or (and rectangle
             (with-native-work
               (let ((image (window-image backend session)))
                 (if (equal path (core:rendered-window run))
                     image
                     (cut-out image rectangle (core:rendered-backend-scale backend))))))
        (error 'ui:ui-not-actionable :run run :key-path path :action :capture
                                     :reason :hidden))))
