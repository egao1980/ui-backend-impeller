(in-package #:ui-backend-impeller/tests)

;;; When the tree is asked for, when updates go out and when requests are performed. The question of
;;; Windows, WM_GETOBJECT, is sent to our own window from the UI thread at the moment a case needs;
;;; the adapter then asks the backend as it does for a client.

;;; ---- with no client ----

(deftest nothing-is-made-for-nobody
  (with-session (run backend (label-program))
    (ok (eql (adapters backend) 1))
    (ok (eq (told backend :state) :waiting))
    (dotimes (i 50) (send run (list :set :label (format nil "~D" i))))
    (resize-window backend 500 400)
    (turn run)
    (ok (eq (told backend :state) :waiting))
    (ok (eql (told backend :trees) 0))
    (ok (eql (told backend :updates) 0))
    (ok (eql (nodes-made run) 0) "the core made no node")
    (ok (null (told backend :error)))))

;;; ---- the first question ----

(deftest the-first-question-makes-the-tree
  (with-session (run backend (label-program))
    (ok (ask-for-the-tree backend))
    (ok (eq (told backend :state) :active))
    (ok (eql (told backend :trees) 1))
    (ok (eql (nodes-made run) 3))
    (ok (ask-for-the-tree backend))
    (turn run)
    (ok (eql (told backend :trees) 1) "the adapter keeps it")
    (ok (eql (told backend :updates) 0))))

;;; ---- updates ----

(deftest one-update-a-turn
  (with-session (run backend (label-program))
    (ask-for-the-tree backend)
    (let ((made (nodes-made run)))
      (dotimes (i 20) (ui:ui-send (list :set :label (format nil "~D" i)) run))
      (ui:backend-wait backend run 0)
      (ok (eql (told backend :updates) 1))
      (ok (eql (- (nodes-made run) made) 1) "only the text"))
    (turn run)
    (ok (eql (told backend :updates) 1))
    (send run '(:set :label "19"))
    (ok (eql (told backend :updates) 1) "nothing changed")
    (queue-window-event backend sdl:+sdl-event-window-exposed+)
    (turn run)
    (ok (eql (told backend :updates) 1) "a frame alone is no news")))

(deftest idle-stays-idle-with-a-client
  (with-loop (run backend value (label-program))
    (on-ui (run) (ask-for-the-tree backend))
    (settle run)
    (let ((wakes (wakes backend)) (updates (told backend :updates)) (trees (told backend :trees)))
      (ok (eql trees 1))
      (sleep 1)
      (ok (<= (- (wakes backend) wakes) 5))
      (ok (eql (told backend :updates) updates))
      (ok (eql (told backend :trees) trees)))))

;;; ---- asked in the middle of something ----

(defclass asking-backend (window:impeller-backend)
  ((moment :initform nil :accessor asking-moment)
   (asked :initform 0 :accessor times-asked))
  (:documentation "Asks its own window for the tree at MOMENT, and counts how often it did."))

(defun ask-at (backend moment)
  (when (eq (asking-moment backend) moment)
    (setf (asking-moment backend) nil)
    (incf (times-asked backend))
    (ask-for-the-tree backend)))

(defmethod ui:backend-set :before ((backend asking-backend) handle property value old)
  (declare (ignore handle property value old))
  (ask-at backend :before-a-change))

(defmethod ui:backend-set :after ((backend asking-backend) handle property value old)
  (declare (ignore handle property value old))
  (ask-at backend :between-changes))

(defmethod ui:backend-commit :before ((backend asking-backend))
  (ask-at backend :before-the-commit))

(defmethod ui:backend-commit :after ((backend asking-backend))
  (ask-at backend :after-the-commit))

(defmethod ui:backend-stop :before ((backend asking-backend))
  (ask-at backend :stop))

(defun call-with-asking (function moment)
  "FUNCTION on a started run and its backend, an ASKING-BACKEND that asks at MOMENT, also while it
starts."
  (let* ((backend (change-class (window:make-impeller-backend :visible nil :scheme :light :width 400
                                                              :height 300)
                                'asking-backend))
         (program (program (lambda (model)
                             (ask-at backend :view)
                             (ui:window (list (ui:text (getf model :label) :key "label")
                                              (ui:text (getf model :label) :key "other"))
                                        :key "main" :title "T"))
                           :init '(:label "one")))
         (run (ui:make-ui-run program backend :agent-access :act)))
    (setf (asking-moment backend) moment)
    (unwind-protect (progn (ui:ui-run-start run)
                           (turn run)
                           (funcall function run backend))
      (ui:backend-stop backend))))

(deftest-parametrize asked-while-it-starts
    ((moment) :ids ("before-the-commit" "after-the-commit")
     (:before-the-commit)
     (:after-the-commit))
  (call-with-asking (lambda (run backend)
                      (ok (eql (times-asked backend) 1))
                      (ok (eq (told backend :state) :active))
                      (ok (eql (told backend :trees) 1) "the tree followed")
                      (ok (null (told backend :error)) "nothing yet is no error")
                      (ok (eql (nodes-made run) 3)))
                    moment))

(deftest-parametrize asked-while-it-works
    ((moment) :ids ("view" "before-a-change" "between-changes" "before-the-commit"
                    "after-the-commit")
     (:view)
     (:before-a-change)
     (:between-changes)
     (:before-the-commit)
     (:after-the-commit))
  (call-with-asking (lambda (run backend)
                      (setf (asking-moment backend) moment)
                      (ui:ui-send '(:set :label "two") run)
                      (ui:backend-wait backend run 0)
                      (ok (eql (times-asked backend) 1))
                      (ok (eql (told backend :trees) 1) "the whole tree came in the same turn")
                      (ok (eql (nodes-made run) 3))
                      (ok (null (told backend :error)))
                      (send run '(:set :label "three"))
                      (ok (eql (told backend :updates) 1) "and updates follow"))
                    nil))

(deftest asked-in-a-frame-and-in-a-live-resize
  (let* ((ask nil) (asked 0) (backend nil)
         (hook (lambda (run)
                 (declare (ignore run))
                 (when ask (setf ask nil) (incf asked) (ask-for-the-tree backend)))))
    (with-session (run it (label-program) :frame-hook hook)
      (setf backend it ask t)
      (ui:ui-send '(:set :label "two") run)
      (ui:backend-wait backend run 0)
      (ok (eql asked 1))
      (ok (eql (told backend :trees) 1) "in a frame")
      (ok (null (told backend :error))))
    (with-session (run it (label-program) :frame-hook hook)
      (setf backend it ask t asked 0)
      ;; the frames of a drag are drawn inside the call of Windows that changes the size
      (resize-window backend 500 400)
      (ok (eql asked 1))
      (ok (eql (told backend :trees) 0) "not in the middle of a drag")
      (turn run)
      (ok (eql (told backend :trees) 1))
      (resize-window backend 600 400)
      (ok (eql (told backend :updates) 0) "no update in a drag either")
      (turn run)
      (ok (<= 1 (told backend :updates) 2))
      (ok (null (told backend :error))))))

;;; ---- requests ----

;;; ---- many of everything ----
