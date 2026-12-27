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
  "Keep CONDITION for the statistics, and for the warning with what was LOST, :TREE or :REQUEST, when
it is the first of SESSION."
  (with-record (record backend)
    (setf (getf record :error) condition)
    (unless (session-trouble session)
      (setf (session-trouble session) (list lost condition)))))

(defun impeller-accessibility-statistics (backend)
  "What assistive clients had of BACKEND, a fresh plist: :STATE, one of :CLOSED, :UNSUPPORTED,
:FAILED, :WAITING and :ACTIVE; how many :TREES and :UPDATES were given; how many requests were
performed (:REQUESTS), :REFUSED, and :DROPPED, which came when the queue was full or still waited at
the stop; :ERROR, the last error or NIL. With several windows the state is the best of theirs: :ACTIVE
when a client has the tree of one. On Linux it is :WAITING again when the last client has gone.
:UNSUPPORTED says that no client gets anything, with no error and no warning: where AccessKit has
nothing for the platform, and on macOS while the package of cl-stack-accesskit has no library for
it. Any thread may ask. The counts and the error go on over a stop."
  (let* ((session (backend-session backend))
         (windows (and session (session-windows session))))
    (flet ((state (bridge)
             (let ((state (bridge-state bridge)) (adapter (bridge-adapter bridge)))
               (if (and (eq state :active) adapter (not (adapter-active-p adapter)))
                   :waiting
                   state))))
      (let ((states (mapcar (lambda (window) (state (window-bridge window))) windows)))
        (with-record (record backend)
          (list* :state (or (find-if (lambda (state) (member state states))
                                     '(:active :waiting :failed :unsupported))
                            :closed)
                 (copy-list record)))))))

(defun warn-of-trouble (session)
  "Have the program told the first error of SESSION, once, in the next batch of the run, where a
handler may do what it likes. The text is fixed: the error's own may have a name or a value of the
window in it."
  (when (and (session-trouble session) (not (session-told-p session)))
    (destructuring-bind (lost condition) (session-trouble session)
      (setf (session-told-p session)
            (ui:ui-backend-warn
             (session-run session)
             (if (eq lost :request)
                 'core:rendered-accessibility-act
                 'core:rendered-accessibility-tree)
             :cause condition
             :message (if (eq lost :request)
                          "A request of an assistive client was not done."
                          "An assistive client may not have the accessibility tree."))))))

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
turn did something. A window that no node shows in goes on owing."
  (dolist (window (session-windows session))
    (let ((bridge (window-bridge window)))
      (when (and (tree-ready-p session bridge)
                 (if active-p (bridge-owed bridge) (eq (bridge-owed bridge) :now)))
        (handler-case (in-window (session window)
                        (setf (bridge-owed bridge) nil)
                        (send-news backend session window))
          (error (condition)
            (keep-trouble backend session condition)
            (begin-again bridge)))))))

;;; ---- requests ----

(defun wake-for-client (backend session)
  "End the wait for an event. A wake does nothing on the UI thread, which is in that wait when macOS
asks there."
  (if (ui:backend-ui-thread-p backend)
      (sdl3:push-user-event)
      (ui:backend-wake backend (session-run session))))

(defun queue-request (backend session bridge request)
  "The action function of BRIDGE's adapter, called while the client waits: on a thread of the system,
or on macOS on the UI thread, in the middle of SDL's wait. The root stays with the request: the client
means the window it has."
  (let ((fate (with-record (record backend)
                (cond ((eq (bridge-state bridge) :closed) :ignored)
                      ((< (length (bridge-requests bridge)) +most-requests+)
                       (push (cons (bridge-root bridge) request) (bridge-requests bridge))
                       :queued)
                      (t (incf (getf record :dropped))
                         :dropped)))))
    (when (eq fate :queued)
      (wake-for-client backend session))))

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
                (and (eq (bridge-owed bridge) :now) (tree-ready-p session bridge)
                     ;; without a node there is nothing to send yet
                     (in-window (session window) t)))))
        (session-windows session)))

(defun window-places (window)
  "Where the SDL_Window WINDOW is on the screen, with and without the frame, each (X0 Y0 X1 Y1), or
NIL when SDL does not say. Under X11 SDL's coordinates are pixels."
  (multiple-value-bind (width height) (sdl3:window-size-in-pixels window)
    (cffi:with-foreign-objects ((numbers :int 6))
      (flet ((place (index) (cffi:mem-aptr numbers :int index))
             (value (index) (cffi:mem-aref numbers :int index)))
        (when (sdl:sdl-get-window-position window (place 0) (place 1))
          ;; a window has no frame until the window manager gave it one
          (unless (sdl:sdl-get-window-borders-size window (place 2) (place 3) (place 4) (place 5))
            (loop for index from 2 to 5 do (setf (cffi:mem-aref numbers :int index) 0)))
          (let ((x (value 0)) (y (value 1)))
            (list (list (- x (value 3)) (- y (value 2))
                        (+ x width (value 5)) (+ y height (value 4)))
                  (list x y (+ x width) (+ y height)))))))))

(defun tell-window (backend session window &optional (event :made))
  "Tell WINDOW's adapter what it does not see by itself after EVENT, the name of a window's event:
whether the window has the keyboard and, under X11, where it is."
  (let ((adapter (bridge-adapter (window-bridge window))) (pointer (window-pointer window)))
    (when adapter
      (handler-case
          (progn
            (when (member event '(:made :focus-gained :focus-lost))
              (tell-focus adapter (logtest (sdl:sdl-get-window-flags pointer)
                                           sdl:+sdl-window-input-focus+)))
            (when (and (member event '(:made :shown :moved :resized :pixel-size-changed :maximized
                                       :restored))
                       (eq (getf (sdl3:window-native-handle pointer) :kind) :x11))
              (let ((places (window-places pointer)))
                (when places (apply #'tell-bounds adapter places)))))
        (error (condition) (keep-trouble backend session condition))))))

(defun open-bridge (backend session window)
  "Make the adapter of WINDOW, before that is shown. A window without one is still good for
everyone who needs no tree, so an error is kept and the start goes on."
  (let ((bridge (window-bridge window)))
    (setf (bridge-state bridge) :waiting)
    (handler-case
        (if (setf (bridge-adapter bridge)
                  (make-adapter (window-pointer window)
                                :tree (lambda () (answer-client backend session window))
                                :action (lambda (request)
                                          (queue-request backend session bridge request))
                                ;; on a thread of AccessKit: the UI thread has to send the tree
                                :wanted (lambda ()
                                          (setf (bridge-owed bridge) :now)
                                          (wake-for-client backend session))
                                :error-function
                                (lambda (condition where)
                                  (unless (typep condition 'tree-not-ready)
                                    (keep-trouble backend session condition
                                                  (if (eq where :action) :request :tree))
                                    (when (eq where :tree) (begin-again bridge))))))
            (tell-window backend session window)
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
