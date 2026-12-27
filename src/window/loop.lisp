(in-package #:ui-backend-impeller)

;;; One turn: wait, take the events, fire the timers, one step of the run, the window's props, at
;;; most one frame. It sleeps unless there is something to do, and whatever keeps it awake is used
;;; up in the same turn.

;;; ---- wakes ----

(defmethod ui:backend-wake ((backend impeller-backend) run)
  (declare (ignore run))
  (let ((session (backend-session backend)))
    ;; the UI thread looks at the queue before it sleeps. It must not take the lock: a thread that
    ;; has it may wait for SDL's lock, which the UI thread has while it is in the watch
    (when (and session (not (ui:backend-ui-thread-p backend)))
      (bt:with-lock-held ((session-wake-lock session))
        (when (and (session-accepting-p session) (not (session-wake-under-way-p session)))
          (sdl3:push-user-event)
          (setf (session-wake-under-way-p session) t))))))

;;; ---- SDL's queue ----

(defun wait-milliseconds (&rest seconds)
  "How long the wait for an event may be: the least of SECONDS that is not NIL, in whole
milliseconds and never too short, or NIL for no limit."
  (let ((bounds (remove nil seconds)))
    (when bounds
      (min #x7FFFFFFF (ceiling (* 1000 (rational (reduce #'min bounds))))))))

(defun take-events (backend session milliseconds)
  "Every event SDL has queued, oldest first, after a wait of at most MILLISECONDS (NIL: no limit)
for the first one. Not marked as work: SDL's wait is where the system runs its loop while a person
drags the edge, and there the watch has to draw."
  (flet ((next (function &rest arguments)
           (handler-case (apply function arguments)
             ;; a non-local exit out of the hook, which stopped at SDL's frames
             (sdl3:sdl3-event-watch-error (condition)
               (keep-failure session condition)
               nil))))
    (let ((oldest (if (eql milliseconds 0)
                      (next #'sdl3:poll-event)
                      (next #'sdl3:wait-event milliseconds))))
      (when (and oldest (not (eql milliseconds 0)))
        (count-wake backend))
      (prog1 (and oldest (cons oldest (loop for event = (next #'sdl3:poll-event)
                                            while event
                                            collect event)))
        ;; after the queue is empty, or a busy sender would never let it be; before the step, so
        ;; that what was queued with no wake of its own is seen by it
        (bt:with-lock-held ((session-wake-lock session))
          (setf (session-wake-under-way-p session) nil))))))

(defun own-event-p (session event)
  "False for an event of another window of this SDL."
  (or (not (member (getf event :type)
                   '(:window :key-down :text-input :text-editing :mouse-motion :mouse-button-down
                     :mouse-button-up :mouse-wheel)))
      (eql (getf event :window-id) (session-window-id session))))

(defun note-window-event (session event)
  "What the loop itself makes of an event of the window."
  (case (getf event :event)
    (:minimized (setf (session-minimised-p session) t))
    ((:shown :restored :maximized)
     (setf (session-minimised-p session) nil
           (session-owed-p session) t))
    ((:exposed :display-scale-changed)
     (setf (session-owed-p session) t))
    (:pixel-size-changed
     ;; not when it comes after a frame in that size: the backend's own size, or a drag's last
     (unless (equal (list (getf event :data1) (getf event :data2)) (session-drawn-pixels session))
       (setf (session-owed-p session) t)))))

(defun new-size (session events)
  "The last size in EVENTS that is not empty, unless this backend asked for it, or for none yet."
  (let ((event (find-if (lambda (event)
                          (and (eq (getf event :event) :pixel-size-changed)
                               (plusp (getf event :data1)) (plusp (getf event :data2))))
                        events :from-end t)))
    (and event
         (session-applied session)
         (not (equal (list (getf event :data1) (getf event :data2)) (session-own-pixels session)))
         event)))

(defun give-events (backend session events continue-p)
  "Give EVENTS to the core while CONTINUE-P answers true. A new scale and the last size come
first: the watch has laid out in that size already, and a click has to meet what is seen."
  (let* ((run (session-run session))
         (window (session-window session))
         (events (remove-if-not (lambda (event) (own-event-p session event)) events))
         (scaled (find :display-scale-changed events :key (lambda (event) (getf event :event))))
         (sized (new-size session events))
         (density (if events (sdl3:window-pixel-density window) 1)))
    (flet ((give (event &optional (scale (core:rendered-backend-scale backend)))
             (let ((input (impeller-event event :scale scale :density density)))
               (when (and input (funcall continue-p))
                 (core:rendered-input run input)))))
      (when scaled
        (give scaled (sdl3:window-display-scale window)))
      (when sized
        (give sized)
        (note-size session (getf sized :data1) (getf sized :data2)))
      (dolist (event events)
        (when (eq (getf event :type) :window)
          (note-window-event session event))
        (unless (or (member (getf event :event) '(:display-scale-changed :pixel-size-changed))
                    (and (eq (getf event :type) :system-theme-changed)
                         (not (follow-system-p backend))))
          (give event))))))

;;; ---- the turn ----

(defparameter +retry-seconds+ 1/10
  "The longest sleep while a frame is owed that had nothing to be drawn on: a covered window tells
nobody when it has something again.")

(defun turn (backend session run seconds fire-one)
  "One turn of at most SECONDS -> true when there was anything to take. FIRE-ONE fires the first
timer of the core, which has to be due, and works only while nothing is queued."
  (note-damage session)                 ; the caller may have stepped the run itself
  (let* ((queued (ui:ui-run-wait run 0))
         (events (take-events backend session
                              (if (or queued (session-failure session) (drawable-p session)
                                      (accessibility-waits-p session))
                                  0
                                  (wait-milliseconds seconds (core:rendered-next-timer run)
                                                     (and (session-retry-p session)
                                                          +retry-seconds+)))))
         (asked nil)
         (fired nil)
         (late nil)
         (drew nil))
    (setf (session-work-start session) (get-internal-real-time)
          (session-retry-p session) nil)
    (labels ((open-p ()
               ;; whatever runs the program's code may end the run or stop the backend
               (and (eq session (backend-session backend))
                    (not (session-stop-wanted-p session))
                    (ui:ui-run-live-p run)))
             (due-p ()
               (let ((seconds (core:rendered-next-timer run)))
                 (and seconds (zerop seconds) (not (ui:ui-run-wait run 0)))))
             (fire ()
               (loop while (and (open-p) (due-p))
                     do (funcall fire-one)
                        (setf fired t))))
      (with-native-work
        (give-events backend session events #'open-p)
        (setf asked (perform-requests backend session #'open-p))
        (fire)
        (when (open-p) (ui:ui-run-step run))
        (fire)                          ; those the queue was in the way of
        (when (open-p)
          (apply-props backend session)
          (note-damage session)
          (when (or (session-failure session) (drawable-p session))
            ;; what came during the first step, or comes during this one, is taken with the frame
            (setf drew t
                  late (ui:ui-run-wait run 0))
            ;; in a step, where ui-protocol's restart ABORT-RUN is
            (ui:ui-run-enqueue-call run (lambda () (frame-call backend session)))
            (when (plusp (ui:ui-run-step run))
              (setf late t)))))
      (let ((taken-p (and (or queued events asked fired late) t)))
        (when (open-p) (send-owed backend session (or taken-p drew)))
        (warn-of-trouble (session-bridge session))
        taken-p))))

(defmethod ui:backend-wait ((backend impeller-backend) run seconds)
  (let ((session (backend-session backend)))
    (cond ((or (null session) *working* (not (ui:ui-run-live-p run)))
           (call-next-method))
          ((session-stop-wanted-p session)
           (ui:backend-stop backend)
           t)
          (t (turn backend session run seconds
                   (lambda () (call-next-method backend run 0)))))))

(defmethod ui:backend-run-loop ((backend impeller-backend) run)
  (loop while (ui:ui-run-live-p run)
        do (ui:backend-wait backend run nil)
           ;; stopped while the run lives: the core's wait does not step
           (when (and (null (backend-session backend)) (ui:ui-run-live-p run))
             (ui:ui-run-step run))))
