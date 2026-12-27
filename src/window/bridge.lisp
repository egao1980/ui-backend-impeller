(in-package #:ui-backend-impeller)

;;; Between the core, which has the accessibility tree and performs what is asked, and the adapter
;;; of the platform. The adapter asks for the tree in the middle of SDL's message handling, on the
;;; UI thread; requests come on threads of the system. Neither may signal anything but an ERROR
;;; there, nor leave by a throw: below are frames that are not Lisp's.

(defparameter +most-requests+ 1000
  "How many requests wait at most. A person makes a few in a second.")

(define-condition tree-not-ready (error) ()
  (:documentation "The answer \"nothing yet\" of the tree function, the only one the layer below has.")
  (:report "The window is at work. Its accessibility tree follows at the end of the turn."))

(defclass bridge ()
  ((adapter :initform nil :accessor bridge-adapter)
   (state :initform :closed :accessor bridge-state
          :documentation "The :STATE of the statistics. :CLOSED also from the start of the stop.")
   ;; the tree
   (owed :initform nil :accessor bridge-owed
         :documentation ":NOW when the clients wait for something, :LATER after a failure, which a
turn that does nothing does not try again; else NIL.")
   (token :initform nil :accessor bridge-token
          :documentation "The core's, of the answer the clients have. NIL: the next one is whole.")
   (root :initform nil :accessor bridge-root :documentation "The core's id of its root.")
   ;; requests: guarded by the lock of the backend's record
   (requests :initform '() :accessor bridge-requests
             :documentation "(ROOT . REQUEST)..., newest first; ROOT is the one the client had."))
  (:documentation "What one window has to do with assistive clients."))

;;; ---- the record, which any thread may read ----

(defmacro with-record ((record backend) &body body)
  "BODY with RECORD, a place, the plist of BACKEND's counts and error, and no other thread at it or
at the requests."
  `(bt:with-lock-held ((accessibility-lock ,backend))
     (symbol-macrolet ((,record (accessibility-record ,backend))) ,@body)))

(defun count-accessibility (backend name &optional (number 1))
  (with-record (record backend)
    (incf (getf record name) number)))

(defun keep-trouble (backend session condition &optional (lost :tree))
  "Keep CONDITION for the statistics, and for the warning its type and what was LOST, :TREE or
:REQUEST, when it is the first of SESSION."
  (with-record (record backend)
    (setf (getf record :error) condition)
    (unless (session-trouble session)
      (setf (session-trouble session) (list lost (type-of condition))))))

(defun impeller-accessibility-statistics (backend)
  "What assistive clients had of BACKEND, a fresh plist: :STATE, one of :CLOSED, :UNSUPPORTED,
:FAILED, :WAITING and :ACTIVE; how many :TREES and :UPDATES were given; how many requests were
performed (:REQUESTS), :REFUSED, and :DROPPED, which came when the queue was full or still waited at
the stop; :ERROR, the last error or NIL. With several windows the state is the best of theirs: :ACTIVE
when a client has the tree of one. Any thread may ask. The counts and the error go on over a stop."
  (let* ((session (backend-session backend))
         (windows (and session (session-windows session))))
    (with-record (record backend)
      (let ((states (mapcar (lambda (window) (bridge-state (window-bridge window))) windows)))
        (list* :state (or (find-if (lambda (state) (member state states))
                                   '(:active :waiting :failed :unsupported))
                          :closed)
               (copy-list record))))))

(defun warn-of-trouble (session)
  "Tell the first error of SESSION. At the end of a turn, where a handler may do what it likes,
and with no text of the error, which may have a name or a value of the window in it."
  (when (and (session-trouble session) (not (session-told-p session)))
    (setf (session-told-p session) t)
    (destructuring-bind (lost type) (session-trouble session)
      ;; The program's handlers run outside of this one. What it stops is the text that cannot be
      ;; written, to a log that was closed for example.
      (handler-case
          (warn "The window goes on, but ~:[an assistive client may not have its accessibility tree~;~
a request of an assistive client was not done~]: ~S. ~
IMPELLER-ACCESSIBILITY-STATISTICS has the error." (eq lost :request) type)
        (error () nil)))))

;;; ---- the tree ----

(defun tree-ready-p (session bridge)
  "True when there is an adapter and the core can be asked: not in the middle of a turn, a commit, a
frame or the stop."
  (and (member (bridge-state bridge) '(:waiting :active)) (session-whole-p session) (not *working*)))

(defun next-answer (session bridge &key update)
  "The tree of the window that is meant, BRIDGE's, for the adapter; with UPDATE what is new since the
last answer, or NIL when nothing is. The core counts it as given."
  (let* ((run (session-run session))
         (answer (if update
                     (core:rendered-accessibility-update run (bridge-token bridge))
                     (core:rendered-accessibility-tree run))))
    (when answer
      (setf (bridge-token bridge) (getf answer :token)
            (bridge-root bridge) (getf answer :root))
      (impeller-accessibility-data answer :update update))))

(defun answer-client (backend session window)
  "The tree function of WINDOW's adapter: the whole tree, or a TREE-NOT-READY."
  (let ((bridge (window-bridge window)))
    (when (eq (bridge-state bridge) :waiting)
      (setf (bridge-state bridge) :active))
    (or (and (tree-ready-p session bridge)
             (in-window (session window)
               (prog1 (next-answer session bridge)
                 (count-accessibility backend :trees))))
        (progn (setf (bridge-owed bridge) :now)
          (error 'tree-not-ready)))))

(defun begin-again (bridge)
  "After a failure nobody knows what the clients have, so the next answer is whole."
  (setf (bridge-token bridge) nil
        (bridge-owed bridge) :later))

(defun send-news (backend session window)
  "Give WINDOW's clients what is new. When they have no tree yet the adapter asks ANSWER-CLIENT."
  (let ((news nil) (bridge (window-bridge window)))
    (update-adapter (bridge-adapter bridge)
                    (lambda () (setf news (next-answer session bridge :update t))))
    (when news (count-accessibility backend :updates))))

(defun send-owed (backend session active-p)
  "The last act of a turn, when it is no longer marked as work: send what is owed. ACTIVE-P: the
turn did something."
  (dolist (window (session-windows session))
    (let ((bridge (window-bridge window)))
      (when (and (tree-ready-p session bridge)
                 (if active-p (bridge-owed bridge) (eq (bridge-owed bridge) :now)))
        (setf (bridge-owed bridge) nil)
        (handler-case (in-window (session window) (send-news backend session window))
          (error (condition)
            (keep-trouble backend session condition)
            (begin-again bridge)))))))

;;; ---- requests ----

(defun queue-request (backend session bridge request)
  "The action function of BRIDGE's adapter, called on a thread of the system while the client waits.
The root stays with the request: the client means the window it has."
  (let ((fate (with-record (record backend)
                (cond ((eq (bridge-state bridge) :closed) :ignored)
                      ((< (length (bridge-requests bridge)) +most-requests+)
                       (push (cons (bridge-root bridge) request) (bridge-requests bridge))
                       :queued)
                      (t (incf (getf record :dropped))
                         :dropped)))))
    (when (eq fate :queued)
      (ui:backend-wake backend (session-run session)))))

(defun perform-request (backend session request root)
  "Do REQUEST of a client that had the window ROOT."
  (let* ((asked (impeller-accessibility-request request root))
         (answer (handler-case
                     (and asked (core:rendered-accessibility-act (session-run session) asked))
                   (error (condition)
                     (keep-trouble backend session condition :request)
                     nil))))
    (count-accessibility backend (if (eq (first answer) :done) :requests :refused))))

(defun perform-requests (backend session continue-p)
  "Do what the clients asked for, oldest first, while CONTINUE-P answers true -> true when there was
something. What comes meanwhile is for the next turn."
  (let ((any-p nil))
    (dolist (window (session-windows session) any-p)
      (let ((requests (with-record (record backend)
                        (reverse (shiftf (bridge-requests (window-bridge window)) '())))))
        (when requests
          (setf any-p t)
          (in-window (session window)
            (loop while (and requests (funcall continue-p))
                  do (destructuring-bind (root . request) (pop requests)
                       (perform-request backend session request root))))
          ;; the run ended, the backend stopped, or the node of the window has gone
          (count-accessibility backend :dropped (length requests)))))))

;;; ---- what the loop and the session call ----

(defun note-change (backend &optional whole-p)
  "The tree of the core is being changed; with WHOLE-P it is whole again."
  (let ((session (backend-session backend)))
    (when session
      (setf (session-whole-p session) whole-p))))

(defmethod ui:backend-insert :before ((backend impeller-backend) parent handle index)
  (declare (ignore parent handle index))
  (note-change backend))

(defmethod ui:backend-remove :before ((backend impeller-backend) parent handle)
  (declare (ignore parent handle))
  (note-change backend))

(defmethod ui:backend-commit :after ((backend impeller-backend))
  (note-change backend t))

(defun accessibility-waits-p (session)
  "True when a client waits for the next turn, so that it must not wait for an event."
  (some (lambda (window)
          (let ((bridge (window-bridge window)))
            (or (bridge-requests bridge)
                (and (eq (bridge-owed bridge) :now) (tree-ready-p session bridge)))))
        (session-windows session)))

(defun open-bridge (backend session window)
  "Make the adapter of WINDOW, before that is shown. A window without one is still good for
everyone who needs no tree, so an error is kept and the start goes on."
  (let ((bridge (window-bridge window)))
    (setf (bridge-state bridge) :waiting)
    (handler-case
        (unless (setf (bridge-adapter bridge)
                      (make-adapter (window-pointer window)
                                    :tree (lambda () (answer-client backend session window))
                                    :action (lambda (request)
                                              (queue-request backend session bridge request))
                                    :error-function
                                    (lambda (condition where)
                                      (unless (typep condition 'tree-not-ready)
                                        (keep-trouble backend session condition
                                                      (if (eq where :action) :request :tree))
                                        (when (eq where :tree) (begin-again bridge))))))
          (setf (bridge-state bridge) :unsupported))
      (error (condition)
        (keep-trouble backend session condition)
        (setf (bridge-state bridge) :failed)))))

(defun close-bridge (backend bridge)
  "Take no more requests, drop those that wait, and free the adapter. The window must still be there:
a client that asks between its end and the adapter's ends the process."
  (with-record (record backend)
    (setf (bridge-state bridge) :closed)
    (incf (getf record :dropped) (length (shiftf (bridge-requests bridge) '()))))
  (release ((bridge-adapter bridge) adapter) (free-adapter adapter)))
