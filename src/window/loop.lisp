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
             ;; of the watch, a non-local exit out of the hook, which stopped at SDL's frames; or of
             ;; the function of a tray's entry
             (sdl3:sdl3-callback-error (condition)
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

(defun note-window-event (session window event)
  "What the loop itself makes of an event of WINDOW."
  (case (getf event :event)
    (:minimized (setf (window-minimised-p window) t))
    (:occluded (setf (window-covered-p window)
                     (not (draws-covered-p (session-graphics session)))))
    ((:shown :restored)
     (setf (window-minimised-p window) nil
           (window-covered-p window) nil
           (window-owed-p window) t))
    (:maximized
     (setf (window-minimised-p window) nil
           (window-owed-p window) t))
    (:exposed
     (setf (window-covered-p window) nil
           (window-owed-p window) t))
    (:display-scale-changed (setf (window-owed-p window) t))
    (:pixel-size-changed
     ;; not when it comes after a frame in that size: the backend's own size, or a drag's last
     (unless (equal (list (getf event :data1) (getf event :data2)) (window-drawn-pixels window))
       (setf (window-owed-p window) t)))
    ;; a system may have ended it with the focus
    (:focus-gained (start-typing window))))

(defun new-size (window events)
  "The last size in EVENTS, WINDOW's, that is not empty, unless this backend asked for it, or for none
yet."
  (let ((event (find-if (lambda (event)
                          (and (eq (getf event :event) :pixel-size-changed)
                               (plusp (getf event :data1)) (plusp (getf event :data2))))
                        events :from-end t)))
    (and event
         (window-applied window)
         (not (own-size-p window (getf event :data1) (getf event :data2)))
         event)))

(defun quit-counts-p (backend)
  "True where SDL's quit is a person's wish: Cmd+Q, the menu and the logout of macOS. Elsewhere it
follows a close request, which the program may have refused."
  (eq (core:host-platform (core:rendered-backend-host backend)) :apple))

(defun ask-to-end (run asked continue-p)
  "Ask each window that shows to close, while CONTINUE-P answers true, but not those whose paths are
in ASKED. When none that shows has a handler for that, nobody can answer and the run ends."
  (let ((paths (remove-if-not (lambda (path) (core:with-rendered-window (run path) t))
                              (core:rendered-windows run))))
    (if (some (lambda (path) (getf (ui:ui-node-props path :run run) :on-close)) paths)
        (dolist (path (set-difference paths asked :test #'equal))
          (when (funcall continue-p)
            (core:with-rendered-window (run path)
              (core:rendered-input run '(:close)))))
        (ui:ui-stop run))))

(defun give-events (backend session events continue-p)
  "Give EVENTS to the core while CONTINUE-P answers true, each inside its window; one of a window that
has gone, or of another window of this SDL, is dropped. A new scale and the last size of a window come
first: the watch has laid out in that size already, and a click has to meet what is seen."
  (when events
    (let ((run (session-run session))
          (windows (loop for window in (session-windows session)
                         collect (cons (window-id window) window)))
          ;; asked now: an event may be the end of the window
          (densities (loop for window in (session-windows session)
                           collect (cons window (sdl3:window-pixel-density
                                                 (window-pointer window))))))
      (labels ((give-input (input)
                 (when (and input (funcall continue-p))
                   (core:rendered-input run input)))
               (density (window) (if window (cdr (assoc window densities)) 1))
               (give (event window &optional (scale (core:rendered-backend-scale backend)))
                 (give-input (impeller-event event :scale scale :density (density window))))
               (catch-up (window events)
                 (let ((scaled (find :display-scale-changed events
                                     :key (lambda (event) (getf event :event))))
                       (sized (new-size window events)))
                   (when scaled
                     (give scaled window (sdl3:window-display-scale (window-pointer window))))
                   (when sized
                     (give sized window)
                     (note-size session window (getf sized :data1) (getf sized :data2)))))
               (take (event window)
                 (cond ((member (getf event :event) '(:display-scale-changed :pixel-size-changed)))
                       ((drop-event-p event)
                        (mapc #'give-input
                              (take-drop window event (core:rendered-backend-scale backend)
                                         (density window))))
                       (t (give event window))))
               (asked-to-close ()
                 ;; SDL's quit comes with the close of the last window, which is asked once
                 (loop for (id . window) in windows
                       when (find-if (lambda (event)
                                       (and (eql (getf event :window-id) id)
                                            (eq (getf event :event) :close-requested)))
                                     events)
                         collect (in-window (session window) (core:rendered-window run)))))
        (loop for (id . window) in windows
              for own = (remove id events :key (lambda (event) (getf event :window-id))
                                          :test-not #'eql)
              when (and own (funcall continue-p))
                do (in-window (session window) (catch-up window own)))
        (dolist (event events)
          (let* ((id (getf event :window-id)) (window (cdr (assoc id windows))))
            (cond (window
                   (when (eq (getf event :type) :window)
                     (note-window-event session window event)
                     (tell-window backend session window (getf event :event)))
                   (in-window (session window) (take event window)))
                  ((eq (getf event :type) :quit)
                   (when (and (quit-counts-p backend) (funcall continue-p))
                     (ask-to-end run (asked-to-close) continue-p)))
                  ;; the system's theme has no window
                  ((and (null id)
                        (or (follow-system-p backend)
                            (not (eq (getf event :type) :system-theme-changed))))
                   (give event nil)))))))))

;;; ---- the turn ----

(defun turn (backend session run seconds fire-one)
  "One turn of at most SECONDS -> true when there was anything to take. FIRE-ONE fires the first
timer of the core, which has to be due, and works only while nothing is queued."
  (note-damage session)                 ; the caller may have stepped the run itself
  (let* ((queued (ui:ui-run-wait run 0))
         (events (take-events backend session
                              (if (or queued (session-failure session) (session-chosen session)
                                      (some #'drawable-p (session-windows session))
                                      (accessibility-waits-p session))
                                  0
                                  (apply #'wait-milliseconds seconds (core:rendered-next-timer run)
                                         (mapcar #'frame-wait (session-windows session))))))
         (chosen nil)
         (asked nil)
         (fired nil)
         (late nil)
         (drew nil))
    (setf (session-work-start session) (get-internal-real-time))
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
                        (setf fired t)))
             (draw ()
               ;; in a step, where ui-protocol's restart ABORT-RUN is. Only the last waits for the
               ;; display: three windows do not take three refreshes
               (loop for (window . more) on (or (remove-if-not #'drawable-p
                                                               (session-windows session))
                                                (list nil))
                     do (let ((window window) (last-p (null more)))
                          (ui:ui-run-enqueue-call
                           run (lambda () (frame-call backend session window last-p)))))
               (when (plusp (ui:ui-run-step run))
                 (setf late t))))
      (with-native-work
        (give-events backend session events #'open-p)
        (setf chosen (give-chosen session #'open-p)
              asked (perform-requests backend session #'open-p))
        (fire)
        (warn-of-trouble session)
        (when (open-p) (ui:ui-run-step run))
        (fire)                          ; those the queue was in the way of
        (when (and chosen (open-p))
          (restore-checkboxes session))
        (when (open-p)
          (dolist (window (session-windows session))
            (in-window (session window) (apply-props session window))
            ;; one of several is shown when there is something in it to see
            (unless (session-many-p session) (show-window backend window)))
          (follow-titles session)
          (note-damage session)
          (when (some #'drawable-p (session-windows session))
            ;; what a person did while the program was busy is about the last picture: before this one
            (give-events backend session (take-events backend session 0) #'open-p))
          (when (and (open-p)
                     (or (session-failure session) (some #'drawable-p (session-windows session))))
            ;; what came during the first step, or comes during this one, is taken with the frame
            (setf drew t
                  late (ui:ui-run-wait run 0))
            (draw)
            (when (and (session-many-p session) (open-p))
              (dolist (window (session-windows session))
                (unless (window-owed-p window) (show-window backend window)))))))
      (let ((taken-p (and (or queued events chosen asked fired late) t)))
        (when (open-p) (send-owed backend session (or taken-p drew)))
        (warn-of-trouble session)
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
