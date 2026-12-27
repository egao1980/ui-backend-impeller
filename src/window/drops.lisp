(in-package #:ui-backend-impeller)

;;; What a person drops on a window from the desktop. SDL tells it in pieces, from :DROP-BEGIN to
;;; :DROP-COMPLETE; the core gets one event for the files and one for the text.

(defun drop-event-p (event)
  (member (getf event :type)
          '(:drop-begin :drop-position :drop-file :drop-text :drop-complete)))

(defun take-drop (window event scale density)
  "Take EVENT, a piece of a drop on WINDOW -> the events for the core when it was the last piece, else
NIL. A drop that never ended is forgotten when the next begins. SCALE and DENSITY as for
IMPELLER-EVENT."
  (destructuring-bind (&key type x y path text &allow-other-keys) event
    (when (eq type :drop-begin)
      (setf (window-drop window) '()))
    (symbol-macrolet ((drop (window-drop window)))
      ;; the place of the last piece that is over the window
      (when (and x y (or (member type '(:drop-position :drop-file :drop-text))
                         (null (getf drop :x))))
        (setf (getf drop :x) x (getf drop :y) y))
      (when (and (eq type :drop-file) path) (push path (getf drop :paths)))
      (when (and (eq type :drop-text) text) (push text (getf drop :texts)))
      (when (eq type :drop-complete)
        (destructuring-bind (&key (x 0) (y 0) paths texts) (shiftf drop '())
          (let ((place (list :x (in-units x scale density) :y (in-units y scale density))))
            (append (when paths
                      (list `(:drop-files ,@place :paths ,(reverse paths))))
                    (when texts
                      (list `(:drop-text ,@place
                              :text ,(format nil "~{~A~^~%~}" (reverse texts))))))))))))
