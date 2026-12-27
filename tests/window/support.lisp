(in-package #:ui-backend-impeller/tests)

;;; Shared by the test files. Only exported names of every system. SDL, GL and Impeller belong to
;;; one thread, so a case opens and closes its whole session on one: the thread that runs the case
;;; (WITH-SESSION, which drives the run by hand) or the one RUN-UI gets (WITH-LOOP, the case being
;;; the second thread). Windows are hidden unless a case says otherwise.

;;; ---- a program from functions ----

(defclass fn-program ()
  ((view :initarg :view :reader program-view)
   (update :initarg :update :initform nil :reader program-update)
   (init :initarg :init :initform '() :reader program-init)
   (subscriptions :initarg :subscriptions :initform '() :reader program-subscriptions)
   (log :initform '() :accessor program-messages)
   (run :initform nil :accessor program-run))
  (:documentation "VIEW: model -> nodes. The model is a plist; (:set KEY VALUE) stores VALUE, any
other message is only written down."))

(defun program-log (program)
  "The messages PROGRAM got, oldest first."
  (reverse (program-messages program)))

(defmethod ui:ui-init ((program fn-program))
  (setf (program-run program) ui:*ui*)
  (copy-list (program-init program)))

(defmethod ui:ui-update ((program fn-program) model message)
  (push message (program-messages program))
  (cond ((program-update program) (funcall (program-update program) model message))
        ((and (consp message) (eq (first message) :set))
         (let ((new (copy-list model)))
           (setf (getf new (second message)) (third message))
           new))
        (t model)))

(defmethod ui:ui-view ((program fn-program) model)
  (funcall (program-view program) model))

(defmethod ui:ui-subscriptions ((program fn-program) model)
  (declare (ignore model))
  (program-subscriptions program))

(defun program (view &rest options)
  (apply #'make-instance 'fn-program :view view options))

(defun window-of (&rest children)
  "A program of one window, key \"main\", title \"T\", that always shows CHILDREN."
  (program (lambda (model)
             (declare (ignore model))
             (ui:window children :key "main" :title "T"))))

(defun label-program ()
  "A window with a text, the model's :LABEL, and a button that sends :PRESSED."
  (program (lambda (model)
             (ui:window (list (ui:text (getf model :label) :key "label")
                              (ui:button "Go" :key "go" :on-click :pressed))
                        :key "main" :title "T"))
           :init '(:label "one")))

;;; ---- a session driven by hand ----

(defun turn (run &optional (seconds 1/50))
  "Batches of RUN and what SDL has queued, until both are at rest."
  (loop repeat 100
        while (ui:ui-run-live-p run)
        do (ui:ui-run-step run)
        while (or (ui:backend-wait (ui:ui-run-backend run) run seconds)
                  (plusp (ui:ui-run-step run)))))

(defun call-with-session (function program &rest options)
  "FUNCTION on a started run of PROGRAM and its backend, a hidden light one of 400 by 300 unless
OPTIONS say otherwise. All of it ends on every way out."
  (let ((backend (apply #'window:make-impeller-backend
                        (append options '(:visible nil :scheme :light :width 400 :height 300)))))
    (unwind-protect
         (let ((run (ui:make-ui-run program backend :agent-access :act)))
           (ui:ui-run-start run)
           (turn run)
           (multiple-value-prog1 (funcall function run backend)
             (when (ui:ui-run-live-p run)
               (ui:ui-stop run)
               (ui:ui-run-step run))))
      (ui:backend-stop backend))))

(defmacro with-session ((run backend program &rest options) &body body)
  `(call-with-session (lambda (,run ,backend) (declare (ignorable ,run ,backend)) ,@body)
                      ,program ,@options))

(defun send (run message)
  "MESSAGE to the program, and what follows from it."
  (ui:ui-send message run)
  (turn run))

;;; ---- a session blocked in its loop, seen from a second thread ----

(defun wait-until (predicate &optional (seconds 20))
  "The true value of PREDICATE, or NIL when it has none after SECONDS: a bound, not a measure."
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        thereis (funcall predicate)
        while (< (get-internal-real-time) end)
        do (sleep 1/100)))

#-darwin
(defun call-with-loop (function program &rest options)
  "RUN-UI of PROGRAM on a thread of its own and FUNCTION, on this one, with the run, the backend
and a function that waits for the end of RUN-UI and answers its value."
  (let* ((backend (apply #'window:make-impeller-backend
                         (append options '(:visible nil :scheme :light :width 400 :height 300))))
         (answer nil)
         (failure nil)
         (thread (bt:make-thread
                  (lambda ()
                    (handler-case
                        (setf answer (ui:run-ui program :backend backend :agent-access :act))
                      (error (condition) (setf failure condition))))
                  :name "ui-backend-impeller/tests ui")))
    (flet ((value ()
             (unless (wait-until (lambda () (not (bt:thread-alive-p thread))))
               (error "RUN-UI did not return"))
             (when failure (error failure))
             answer))
      (unwind-protect
           (progn
             (unless (wait-until (lambda () (or failure (program-run program))))
               (error "the program did not start"))
             (when failure (error failure))
             ;; the loop takes calls, so the first mount is over; its frame may follow
             (ui:ui-call (constantly t) :run (program-run program) :wait t)
             (funcall function (program-run program) backend #'value))
        (let ((run (program-run program)))
          (when (and run (ui:ui-run-live-p run)) (ui:ui-stop run)))
        (unless (wait-until (lambda () (not (bt:thread-alive-p thread))))
          (error "the UI thread did not end"))))))

;; macOS gives a window to the main thread alone, which is the one of the tests
#+darwin
(defun call-with-loop (function program &rest options)
  "RUN-UI of PROGRAM on this thread and FUNCTION, on one of its own, with the run, the backend and a
function that waits for the end of RUN-UI and answers its value."
  (let* ((backend (apply #'window:make-impeller-backend
                         (append options '(:visible nil :scheme :light :width 400 :height 300))))
         (stats rove/stats:*stats*)
         (output *standard-output*)
         (ended nil)
         (answer nil)
         (failure nil)
         (case-values '())
         (case-failure nil))
    (labels ((value ()
               (unless (wait-until (lambda () ended)) (error "RUN-UI did not return"))
               (when failure (error failure))
               answer)
             (perform ()
               (unless (wait-until (lambda () (or ended (program-run program))))
                 (error "the program did not start"))
               (when failure (error failure))
               (ui:ui-call (constantly t) :run (program-run program) :wait t)
               (funcall function (program-run program) backend #'value))
             (act ()
               ;; what the case finds is counted for the test that waits here
               (let ((rove/stats:*stats* stats) (*standard-output* output))
                 (handler-case (setf case-values (multiple-value-list (perform)))
                   (error (condition) (setf case-failure condition)))
                 (let ((run (program-run program)))
                   (when (and run (ui:ui-run-live-p run)) (ui:ui-stop run))))))
      (let ((thread (bt:make-thread #'act :name "ui-backend-impeller/tests case")))
        (handler-case (setf answer (ui:run-ui program :backend backend :agent-access :act))
          (error (condition) (setf failure condition)))
        (setf ended t)
        (unless (wait-until (lambda () (not (bt:thread-alive-p thread))) 60)
          (error "the case did not end"))
        (when case-failure (error case-failure))
        (values-list case-values)))))

(defmacro with-loop ((run backend value program &rest options) &body body)
  `(call-with-loop (lambda (,run ,backend ,value)
                     (declare (ignorable ,run ,backend ,value))
                     ,@body)
                   ,program ,@options))

(defmacro on-ui ((run) &body body)
  "BODY on the UI thread of RUN -> its value."
  `(ui:ui-call (lambda () ,@body) :run ,run :wait t))

;;; ---- what SDL itself says ----

(defun window-size (backend)
  "(WIDTH HEIGHT) of the window in pixels."
  (cffi:with-foreign-objects ((width :int) (height :int))
    (sdl3:with-sdl3-float-traps
      (sdl:sdl-get-window-size-in-pixels (window:impeller-window backend) width height))
    (list (cffi:mem-ref width :int) (cffi:mem-ref height :int))))

(defun window-flag-p (backend flag)
  (logtest flag (sdl:sdl-get-window-flags (window:impeller-window backend))))

(defun resize-window (backend width height)
  "Give the window another size in SDL's units, as a person's drag does at its end. SDL calls its
event watches before this returns. Where the system gives the size later this waits for it."
  (sdl3:with-sdl3-float-traps
      (sdl:sdl-set-window-size (window:impeller-window backend) width height)
    (unless (sdl:sdl-sync-window (window:impeller-window backend))
      (error "SDL_SyncWindow timed out: the system has not given the window its new size."))))

(defun queue-event (backend type struct &rest slots)
  "Queue an SDL event of TYPE with SLOTS of the foreign STRUCT, for the window of BACKEND."
  (let ((union '(:union sdl:sdl-event)))
    (cffi:with-foreign-object (event union)
      (dotimes (i (cffi:foreign-type-size union))
        (setf (cffi:mem-aref event :uint8 i) 0))
      (setf (cffi:foreign-slot-value event union :type) type
            (cffi:foreign-slot-value event struct :window-id)
            (sdl:sdl-get-window-id (window:impeller-window backend)))
      (loop for (slot value) on slots by #'cddr
            do (setf (cffi:foreign-slot-value event struct slot) value))
      (sdl3:with-sdl3-float-traps (sdl:sdl-push-event event)))))

(defun queue-key (backend key &rest slots)
  (apply #'queue-event backend sdl:+sdl-event-key-down+ '(:struct sdl:sdl-keyboard-event)
         :key key :down t slots))

(defun queue-window-event (backend type)
  (queue-event backend type '(:struct sdl:sdl-window-event)))

(defun everything-gone-p (backend)
  "True when BACKEND holds nothing native and SDL is closed."
  (and (loop for (nil count) on (window:impeller-backend-resources backend) by #'cddr
             always (eql count 0))
       (null (window:impeller-window backend))
       (zerop (sdl:sdl-was-init 0))))

;;; ---- frames ----

(defun frames (backend)
  (getf (window:impeller-frame-statistics backend) :frames))

(defun wakes (backend)
  (getf (window:impeller-frame-statistics backend) :wakes))

;;; ---- pictures ----

(defun picture-size (image)
  (list (image:image-width image) (image:image-height image)))

(defun pixel (image x y)
  "Red, green, blue and alpha at column X of row Y, row 0 the top."
  (let ((at (* 4 (+ x (* y (image:image-width image))))) (octets (image:image-pixels image)))
    (values (aref octets at) (aref octets (+ at 1)) (aref octets (+ at 2)) (aref octets (+ at 3)))))

(defun same-picture-p (one other)
  (and (equal (picture-size one) (picture-size other))
       (equalp (image:image-pixels one) (image:image-pixels other))))

(defun colors (image)
  "How many different colours IMAGE has."
  (let ((seen (make-hash-table)) (octets (image:image-pixels image)))
    (loop for i from 0 below (length octets) by 4
          do (setf (gethash (logior (ash (aref octets i) 16) (ash (aref octets (+ i 1)) 8)
                                    (aref octets (+ i 2)))
                            seen)
                   t))
    (hash-table-count seen)))

(defun ink-p (image expect x y width height)
  "Whether canvas-protocol's judge finds what EXPECT says, :SOME or :NONE, in the box of whole
pixels: ink that is not the colour of the top left pixel."
  (values (canvas:judge-draw-probe
           (list :rule :ink :rect (list x y width height)
                 :background (subseq (multiple-value-list (pixel image 0 0)) 0 3)
                 :expect expect)
           (lambda (x y) (pixel image x y)))))
