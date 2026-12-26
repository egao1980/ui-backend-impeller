(in-package #:ui-backend-impeller)

;;; Every export of the contract, not implemented. The solver deletes this file.

(defun not-implemented (name)
  (error "not implemented: ~(~A~)" name))

(defclass impeller-host (core:rendered-host) ()
  (:documentation "SDL as the host of the core."))

(defclass impeller-backend (core:rendered-backend) ()
  (:documentation "A backend in an SDL3 window drawn with Impeller."))

(defun make-impeller-backend (&key visible width height theme scheme images rules frame-hook)
  (declare (ignore visible width height theme scheme images rules frame-hook))
  (not-implemented 'make-impeller-backend))

(defun impeller-backend-visible-p (backend)
  (declare (ignore backend))
  (not-implemented 'impeller-backend-visible-p))

(defun impeller-event (event &key scale density)
  (declare (ignore event scale density))
  (not-implemented 'impeller-event))

(defun impeller-window (backend)
  (declare (ignore backend))
  (not-implemented 'impeller-window))

(defun impeller-backend-resources (backend)
  (declare (ignore backend))
  (not-implemented 'impeller-backend-resources))

(defun impeller-frame-statistics (backend)
  (declare (ignore backend))
  (not-implemented 'impeller-frame-statistics))
