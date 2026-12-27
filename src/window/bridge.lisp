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
   (whole-p :initform nil :accessor bridge-whole-p
            :documentation "False before the first commit is over, and while the tree is changed.")
   (owed :initform nil :accessor bridge-owed
         :documentation ":NOW when the clients wait for something, :LATER after a failure, which a
turn that does nothing does not try again; else NIL.")
   (token :initform nil :accessor bridge-token
          :documentation "The core's, of the answer the clients have. NIL: the next one is whole.")
   (root :initform nil :accessor bridge-root :documentation "The core's id of its root.")
   ;; requests: guarded by the lock of the backend's record
   (requests :initform '() :accessor bridge-requests
             :documentation "(ROOT . REQUEST)..., newest first; ROOT is the one the client had.")
   ;; errors
   (trouble :initform nil :accessor bridge-trouble
            :documentation "What the session's first error cost, :TREE or :REQUEST, and its type, or NIL.")
   (told-p :initform nil :accessor bridge-told-p :documentation "True when it was warned of."))
  (:documentation "What one session has to do with assistive clients."))

;;; ---- the record, which any thread may read ----

(defmacro with-record ((record backend) &body body)
  "BODY with RECORD, a place, the plist of BACKEND's counts and error, and no other thread at it or
at the requests."
  `(bt:with-lock-held ((accessibility-lock ,backend))
     (symbol-macrolet ((,record (accessibility-record ,backend))) ,@body)))

(defun count-accessibility (backend name &optional (number 1))
  (with-record (record backend)
    (incf (getf record name) number)))

(defun keep-trouble (backend bridge condition &optional (lost :tree))
  "Keep CONDITION for the statistics, and for the warning its type and what was LOST, :TREE or
:REQUEST, when it is the first."
  (with-record (record backend)
    (setf (getf record :error) condition)
    (unless (bridge-trouble bridge)
      (setf (bridge-trouble bridge) (list lost (type-of condition))))))

(defun impeller-accessibility-statistics (backend)
  "What assistive clients had of BACKEND, a fresh plist: :STATE, one of :CLOSED, :UNSUPPORTED,
:FAILED, :WAITING and :ACTIVE; how many :TREES and :UPDATES were given; how many requests were
performed (:REQUESTS), :REFUSED, and :DROPPED, which came when the queue was full or still waited at
the stop; :ERROR, the last error or NIL. Any thread may ask. The counts and the error go on over a
stop."
  (let ((session (backend-session backend)))
    (with-record (record backend)
      (list* :state (if session (bridge-state (session-bridge session)) :closed)
             (copy-list record)))))

(defun warn-of-trouble (bridge)
  "Tell the first error of the session. At the end of a turn, where a handler may do what it likes,
and with no text of the error, which may have a name or a value of the window in it."
  (when (and (bridge-trouble bridge) (not (bridge-told-p bridge)))
    (setf (bridge-told-p bridge) t)
    (destructuring-bind (lost type) (bridge-trouble bridge)
      ;; The program's handlers run outside of this one. What it stops is the text that cannot be
      ;; written, to a log that was closed for example.
      (handler-case
          (warn "The window goes on, but ~:[an assistive client may not have its accessibility tree~;~
a request of an assistive client was not done~]: ~S. ~
IMPELLER-ACCESSIBILITY-STATISTICS has the error." (eq lost :request) type)
        (error () nil)))))

;;; ---- the tree ----

(defun tree-ready-p (bridge)
  "True when there is an adapter and the core can be asked: not in the middle of a turn, a commit, a
frame or the stop."
  (and (member (bridge-state bridge) '(:waiting :active)) (bridge-whole-p bridge) (not *working*)))

(defun next-answer (session &key update)
  "The tree of SESSION's run for the adapter; with UPDATE what is new since the last answer, or NIL
when nothing is. The core counts it as given."
  (let* ((bridge (session-bridge session)) (run (session-run session))
         (answer (if update
                     (core:rendered-accessibility-update run (bridge-token bridge))
                     (core:rendered-accessibility-tree run))))
    (when answer
      (setf (bridge-token bridge) (getf answer :token)
            (bridge-root bridge) (getf answer :root))
      (impeller-accessibility-data answer :update update))))

(defun answer-client (backend session)
  "The tree function of the adapter: the whole tree, or a TREE-NOT-READY."
  (let ((bridge (session-bridge session)))
    (when (eq (bridge-state bridge) :waiting)
      (setf (bridge-state bridge) :active))
    (unless (tree-ready-p bridge)
      (setf (bridge-owed bridge) :now)
      (error 'tree-not-ready))
    (prog1 (next-answer session)
      (count-accessibility backend :trees))))

(defun begin-again (bridge)
  "After a failure nobody knows what the clients have, so the next answer is whole."
  (setf (bridge-token bridge) nil
        (bridge-owed bridge) :later))

(defun send-news (backend session)
  "Give the clients what is new. When they have no tree yet the adapter asks ANSWER-CLIENT."
  (let ((news nil))
    (update-adapter (bridge-adapter (session-bridge session))
                    (lambda () (setf news (next-answer session :update t))))
    (when news (count-accessibility backend :updates))))

(defun send-owed (backend session active-p)
  "The last act of a turn, when it is no longer marked as work: send what is owed. ACTIVE-P: the
turn did something."
  (let ((bridge (session-bridge session)))
    (when (and (tree-ready-p bridge)
               (if active-p (bridge-owed bridge) (eq (bridge-owed bridge) :now)))
      (setf (bridge-owed bridge) nil)
      (handler-case (send-news backend session)
        (error (condition)
          (keep-trouble backend bridge condition)
          (begin-again bridge))))))

;;; ---- requests ----

(defun queue-request (backend session request)
  "The action function of the adapter, called on a thread of the system while the client waits. The
root stays with the request: the client means the window it has."
  (let* ((bridge (session-bridge session))
         (fate (with-record (record backend)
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
                     (keep-trouble backend (session-bridge session) condition :request)
                     nil))))
    (count-accessibility backend (if (eq (first answer) :done) :requests :refused))))

(defun perform-requests (backend session continue-p)
  "Do what the clients asked for, oldest first, while CONTINUE-P answers true -> true when there was
something. What comes meanwhile is for the next turn."
  (let* ((bridge (session-bridge session))
         (requests (with-record (record backend)
                     (reverse (shiftf (bridge-requests bridge) '())))))
    (when requests
      (loop while (and requests (funcall continue-p))
            do (destructuring-bind (root . request) (pop requests)
                 (perform-request backend session request root)))
      ;; the run ended or the backend stopped
      (count-accessibility backend :dropped (length requests))
      t)))

;;; ---- what the loop and the session call ----

(defun note-change (backend &optional whole-p)
  "The tree of the core is being changed; with WHOLE-P it is whole again."
  (let ((session (backend-session backend)))
    (when session
      (setf (bridge-whole-p (session-bridge session)) whole-p))))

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
  (let ((bridge (session-bridge session)))
    (or (bridge-requests bridge)
        (and (eq (bridge-owed bridge) :now) (tree-ready-p bridge)))))

(defun open-bridge (backend session)
  "Make the adapter of SESSION's window, before that is shown. A window without one is still good for
everyone who needs no tree, so an error is kept and the start goes on."
  (let ((bridge (session-bridge session)))
    (setf (bridge-state bridge) :waiting)
    (handler-case
        (unless (setf (bridge-adapter bridge)
                      (make-adapter (session-window session)
                                    :tree (lambda () (answer-client backend session))
                                    :action (lambda (request)
                                              (queue-request backend session request))
                                    :error-function
                                    (lambda (condition where)
                                      (unless (typep condition 'tree-not-ready)
                                        (keep-trouble backend bridge condition (if (eq where :action) :request :tree))
                                        (when (eq where :tree) (begin-again bridge))))))
          (setf (bridge-state bridge) :unsupported))
      (error (condition)
        (keep-trouble backend bridge condition)
        (setf (bridge-state bridge) :failed)))))

(defun close-bridge (backend bridge)
  "Take no more requests, drop those that wait, and free the adapter. The window must still be there:
a client that asks between its end and the adapter's ends the process."
  (with-record (record backend)
    (setf (bridge-state bridge) :closed)
    (incf (getf record :dropped) (length (shiftf (bridge-requests bridge) '()))))
  (release ((bridge-adapter bridge) adapter) (free-adapter adapter)))
