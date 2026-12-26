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

(deftest another-window-node-is-another-tree
  ;; the root of the core changes with the window node; a tree of the layer keeps its root
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:button (getf model :label) :key "go"))
                                       :key (getf model :window) :title (getf model :window)))
                          :init '(:label "Go" :window "one"))))
    (with-client (run backend value program)
      (ok (equal (shown-tree) '("Window" "one" ("Button" "Go"))))
      (ui:ui-send '(:set :window "two") run)
      (settle run)
      (ok (equal (shown-tree) '("Window" "two" ("Button" "Go"))))
      (ui:ui-send '(:set :label "Stay") run)
      (settle run)
      (ok (equal (shown-tree) '("Window" "two" ("Button" "Stay"))))
      (ok (null (told backend :error))))))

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

(deftest requests-are-performed-in-order-by-the-ui-thread
  (let ((threads '()))
    (let ((program (program (lambda (model)
                              (declare (ignore model))
                              (ui:window (list (ui:button "One" :key "one" :on-click :one)
                                               (ui:button "Two" :key "two" :on-click :two))
                                         :key "main" :title "T"))
                            :update (lambda (model message)
                                      (declare (ignore message))
                                      (push (bt:current-thread) threads)
                                      model))))
      (with-client (run backend value program)
        (find-element "one" "Button" "One")
        (find-element "two" "Button" "Two")
        (call-while-blocked (lambda ()
                              (dolist (name '("one" "two" "two" "one"))
                                (ok (eq (ask "invoke" name) t) "the call came back meanwhile"))
                              (ok (null (program-log program)))
                              (ok (eql (told backend :requests) 0)))
                            run)
        (settle run)
        (ok (equal (program-log program) '(:one :two :two :one)))
        (ok (eql (told backend :requests) 4))
        (let ((ui (on-ui (run) (bt:current-thread))))
          (ok (and threads (every (lambda (thread) (eq thread ui)) threads))))))))

(deftest a-flood-is-bounded
  (with-client (run backend value (field-program "some text"))
    (find-element "x" "Edit")
    (call-while-blocked (lambda () (ok (eql (ask "flood" "x" "1500") 1500))) run)
    (settle run)
    (ok (eql (told backend :requests) 1000))
    (ok (eql (told backend :dropped) 500))
    (ok (equal (on-ui (run) (core:rendered-text-selection run +field+))
               (cons (mod 1000 7) (mod 1000 7)))
        "the newest were dropped")
    (act run "select-text" "x" "0" "4")
    (ok (equal (ask "selected-text" "x") '("some")) "and it goes on")
    (ok (null (told backend :error)))))

(deftest no-agent-access-is-needed
  ;; a request is what the person at the machine asks for, through a program of theirs
  (let* ((program (label-program))
         (backend (window:make-impeller-backend :visible nil :scheme :light :width 400 :height 300))
         (thread (bt:make-thread (lambda () (ui:run-ui program :backend backend)))))
    (unwind-protect
         (progn
           (wait-until (lambda () (program-run program)))
           (let ((run (program-run program)))
             (settle run)
             (ok (eq (attach run backend) t))
             (find-element "go" "Button" "Go")
             (ok (eq (act run "invoke" "go") t))
             (ok (equal (program-log program) '(:pressed)))))
      (when (program-run program) (ui:ui-stop (program-run program)))
      (bt:join-thread thread))))

;;; ---- many of everything ----

(deftest a-client-that-comes-late-sees-what-is-there-now
  (with-loop (run backend value (label-program))
    (dotimes (i 50) (on-ui (run) (ui:ui-send (list :set :label (format nil "text ~D" i)) run)))
    (settle run)
    (ok (eql (told backend :trees) 0))
    (ok (eq (attach run backend) t))
    (ok (find-element "text" "Text" "text 49"))
    (ok (eql (told backend :trees) 1))))

(deftest a-node-that-is-gone
  (let ((program (program (lambda (model)
                            (ui:window (unless (getf model :gone)
                                         (list (ui:button "Go" :key "go" :on-click :pressed)))
                                       :key "main" :title "T")))))
    (with-client (run backend value program)
      (find-element "go" "Button" "Go")
      (ui:ui-send '(:set :gone t) run)
      (settle run)
      (ok (equal (ask "get" "go" "Name") '(:error "ElementNotAvailable")))
      (ok (eq (first (act run "invoke" "go")) :error))
      (ok (equal (program-log program) '((:set :gone t))))
      (ok (null (told backend :error))))))

(deftest a-thousand-commits-while-a-client-reads
  (with-client (run backend value (label-program))
    (find-element "go" "Button" "Go")
    (send-command "storm" "go" "2000")
    (dotimes (i 1000) (on-ui (run) (ui:ui-send (list :set :label (format nil "~D" i)) run)))
    (settle run)
    (ok (eql (take-answer) 2000) "each read was answered")
    (ok (find-element "text" "Text" "999"))
    (ok (<= 1 (told backend :updates) 1100))
    (ok (eql (told backend :trees) 1))
    (ok (null (told backend :error)))))
