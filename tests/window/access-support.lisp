(in-package #:ui-backend-impeller/tests)

;;; For the tests of accessibility in the window: the messages Windows sends to our own window, and
;;; a UI Automation client in a second process, tests/window/uia-client.ps1. The windows stay
;;; hidden. The client is started on a private desktop only (client-cases).

(defmacro user32 (name result &rest types-and-values)
  "Call a function of user32 or kernel32, which every process on Windows has."
  `(cffi:foreign-funcall ,name ,@types-and-values ,result))

(defun window-handle (backend)
  "The HWND of BACKEND's window, an integer."
  (cffi:pointer-address
   (sdl:sdl-get-pointer-property (sdl:sdl-get-window-properties (window:impeller-window backend))
                                 "SDL.window.win32.hwnd" (cffi:null-pointer))))

(defun send-message (backend message &optional (parameter 0))
  "SendMessageW to our own window, on its own thread. The desktop's focus does not move."
  (sdl3:with-sdl3-float-traps
    (user32 "SendMessageW" :int64 :pointer (cffi:make-pointer (window-handle backend))
                                  :uint32 message :uint64 0 :int64 parameter)))

(defun ask-for-the-tree (backend)
  "Ask the window for its UI Automation root, as Windows does when a client comes (WM_GETOBJECT
with UiaRootObjectId). On the window's thread. True when an adapter answered."
  (plusp (send-message backend #x3D -25)))

(defun focus-window (backend)
  "The message Windows sends when the window gets the focus. The focus stays where it is."
  (send-message backend 7))

(defun unfocus-window (backend) (send-message backend 8))

(defun client-origin (backend)
  "(X Y) of the window's client area on the screen, in pixels."
  (cffi:with-foreign-object (point :int32 2)
    (setf (cffi:mem-aref point :int32 0) 0 (cffi:mem-aref point :int32 1) 0)
    (user32 "ClientToScreen" :int32 :pointer (cffi:make-pointer (window-handle backend))
                                    :pointer point)
    (list (cffi:mem-aref point :int32 0) (cffi:mem-aref point :int32 1))))

;;; ---- what the bridge says of itself ----

(defun told (backend name)
  "The value of NAME in the accessibility statistics."
  (getf (window:impeller-accessibility-statistics backend) name))

(defun adapters (backend)
  (getf (window:impeller-backend-resources backend) :adapters))

(defun nothing-native-left-p ()
  "True when cl-stack-accesskit holds nothing."
  (loop for (nil count) on (cl-stack-accesskit:accesskit-live-counts) by #'cddr
        always (eql count 0)))

(defun nodes-made (run) (getf (core:rendered-counts run) :accessibility))

;;; ---- the client ----

(defstruct (uia-client (:copier nil)) process reader (answers '()) (lock (bt:make-lock)))

(defvar *uia-client* nil "One process serves every case.")

(defun start-uia-client ()
  "The client can take the focus of its desktop, so there is none on a desktop that is not private."
  (cl-stack-accesskit.desktop:require-private-desktop)
  (let* ((file (asdf:system-relative-pathname "ui-backend-impeller" "tests/window/uia-client.ps1"))
         (process (uiop:launch-program (list "pwsh" "-NoProfile" "-MTA" "-File"
                                             (uiop:native-namestring file))
                                       :input :stream :output :stream :external-format :utf-8))
         (client (make-uia-client :process process)))
    (setf (uia-client-reader client)
          (bt:make-thread
           (lambda ()
             (loop for line = (read-line (uiop:process-info-output process) nil)
                   do (bt:with-lock-held ((uia-client-lock client))
                        (setf (uia-client-answers client)
                              (append (uia-client-answers client) (list (or line :end)))))
                   while line))
           :name "uia client answers"))
    client))

(defun uia-client ()
  (or *uia-client* (setf *uia-client* (start-uia-client))))

(defun stop-uia-client ()
  (when *uia-client*
    (close (uiop:process-info-input (uia-client-process *uia-client*)))
    (uiop:wait-process (uia-client-process *uia-client*))
    (bt:join-thread (uia-client-reader *uia-client*))
    (setf *uia-client* nil)))

(teardown (stop-uia-client))

(defun send-command (&rest fields)
  "Send a command and do not wait: the answer is TAKE-ANSWER's."
  (let ((stream (uiop:process-info-input (uia-client-process (uia-client)))))
    (format stream (format nil "~~{~~A~~^~C~~}~~%" #\Tab) fields)
    (finish-output stream)))

(defun take-answer (&optional (seconds 60))
  "What the client answers to the oldest command, or (:ERROR type). A line break is U+2028."
  (let* ((client (uia-client))
         (line (wait-until (lambda ()
                             (bt:with-lock-held ((uia-client-lock client))
                               (pop (uia-client-answers client))))
                           seconds)))
    (cond ((null line) (error "The UI Automation client did not answer in ~D seconds." seconds))
          ((eq line :end) (setf *uia-client* nil) (error "The UI Automation client ended."))
          (t (let ((form (with-standard-io-syntax
                           (let ((*read-eval* nil)) (read-from-string line)))))
               (if (eq (first form) :ok) (second form) form))))))

(defun ask (&rest fields)
  (apply #'send-command fields)
  (take-answer))

(defun attach (run backend)
  (ask "attach" (on-ui (run) (window-handle backend))
       (user32 "GetCurrentProcessId" :uint32)))

(defun find-element (variable kind &optional (name "*"))
  "The first element of KIND called NAME is VARIABLE in the client from now on -> T, or NIL."
  (ask "find" variable kind name))

(defun shown-tree ()
  "(KIND NAME CHILD...) of the window for the client, without the title bar, which is Windows' own."
  (let ((dump (ask "dump" "root")))
    (list* (first dump) (second dump) (remove "TitleBar" (cddr dump) :key #'first :test #'equal))))

(defun client-sees (expected &rest fields)
  "True when the client's answer to FIELDS becomes EXPECTED: what a client asks for is done after
its call came back."
  (wait-until (lambda () (equalp (apply #'ask fields) expected)) 10))

(defun call-with-client (function program &rest options)
  "That no window comes to the front of the person's desktop is watched from there
(access-desktop-test); on the private one it may."
  (apply #'call-with-loop
         (lambda (run backend value)
           (ok (eq (attach run backend) t) "the client is attached")
           (funcall function run backend value))
         program options))

(defmacro with-client ((run backend value program &rest options) &body body)
  "BODY while PROGRAM runs in a loop of its own and the client is attached to its window. VALUE is
WITH-LOOP's."
  `(call-with-client (lambda (,run ,backend ,value)
                       (declare (ignorable ,run ,backend) (ignorable ,value))
                       ,@body)
                     ,program ,@options))

(defun settle (run)
  "What the UI thread was asked before this is done when it returns, with the messages and the
update that came of it: each call is one turn at least. It can answer before its turn sends the
update, so there is one call more than turns that matter."
  (dotimes (i 4) (on-ui (run) t)))

(defun act (run &rest fields)
  "The client asks for something, and what came of it is done -> its answer."
  (prog1 (apply #'ask fields) (settle run)))

(defun call-while-blocked (function run)
  "FUNCTION while the UI thread of RUN stands still inside a call and takes no message."
  (let ((inside (bt:make-semaphore)) (gate (bt:make-semaphore)))
    (ui:ui-call (lambda () (bt:signal-semaphore inside) (bt:wait-on-semaphore gate)) :run run)
    (bt:wait-on-semaphore inside)
    (unwind-protect (funcall function) (bt:signal-semaphore gate))))
