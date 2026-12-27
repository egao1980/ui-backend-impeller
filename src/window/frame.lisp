(in-package #:ui-backend-impeller)

;;; Frames: when one is owed, drawing it, what it cost, and what becomes of an error.

(defun note-damage (session)
  "The core forgets the damage it tells, so a frame is owed from here on."
  (dolist (window (session-windows session))
    (when (in-window (session window) (core:rendered-damage (session-run session)))
      (setf (window-owed-p window) t))))

(defparameter +retry-seconds+ 1/10
  "How long a frame that had nothing to be drawn on waits for the next try.")

(defun frame-wait (window)
  "In how many seconds WINDOW is to be drawn, 0 for now. NIL when it owes no frame, and when only an
event will say that there is something to draw on: until then the loop may sleep."
  (when (and (window-owed-p window)
             (not (window-minimised-p window))
             ;; one that was never shown is drawn into a texture
             (not (and (window-covered-p window) (window-shown-p window))))
    (let ((at (window-retry-at window)))
      (if at
          (max 0 (/ (- at (get-internal-real-time)) internal-time-units-per-second))
          0))))

(defun drawable-p (window)
  "True when WINDOW owes a frame that is to be drawn now."
  (eql (frame-wait window) 0))

(defun milliseconds (from to)
  (/ (* 1d3 (- to from)) internal-time-units-per-second))

(defun count-frame (backend &rest times)
  "One more frame, with TIMES, a plist of what its parts took in milliseconds."
  (let ((old (statistics backend)))
    (setf (statistics backend)
          (list* :frames (1+ (getf old :frames)) :wakes (getf old :wakes)
                 (loop for (part time) on times by #'cddr
                       collect part
                       collect (list time (max time (second (getf old part)))))))))

(defun count-wake (backend)
  (let ((new (copy-list (statistics backend))))
    (incf (getf new :wakes))
    (setf (statistics backend) new)))

(defun draw-frame (backend session window wait-p)
  "Draw the picture of WINDOW on it, whole. Then the hook. The frame is no longer owed, also when it
fails: the same picture is not tried again. When there is nothing to draw on it is still owed, and
no frame. With WAIT-P wait for the display."
  (setf (window-owed-p window) nil
        (window-retry-at window) nil)
  (in-window (session window)
    (let ((graphics (session-graphics session)) (target (window-target window)))
      (begin-drawing graphics target)
      (multiple-value-bind (width height) (note-pixels window)
        (when (and (plusp width) (plusp height))
          (let* ((run (session-run session))
                 (hook (frame-hook backend))
                 (picture (core:rendered-draw-list run))
                 (updated (get-internal-real-time)))
            (if (draw-picture graphics (session-renderer session) target picture
                              :scale (core:rendered-backend-scale backend)
                              :width width :height height :hidden-p (not (window-shown-p window)))
                (let ((drawn (get-internal-real-time)))
                  (present-picture graphics target wait-p)
                  (let ((swapped (get-internal-real-time))
                        (began (session-work-start session)))
                    (setf (window-drawn-pixels window) (list width height)
                          ;; for another window's frame in this turn
                          (session-work-start session) swapped)
                    ;; it may stop the backend: nothing of SESSION is used after it
                    (when hook (funcall hook run))
                    (count-frame backend
                                 :update (milliseconds began updated)
                                 :draw (milliseconds updated drawn)
                                 :swap (milliseconds drawn swapped))))
                (setf (window-owed-p window) t
                      (window-retry-at window) (+ (get-internal-real-time)
                                                  (ceiling (* +retry-seconds+
                                                              internal-time-units-per-second)))))))))))

(defun frame-call (backend session window wait-p)
  "What the queue of the run is given for a frame of WINDOW; NIL for WINDOW when there is only an
error to tell. An error of the frame, and one that was kept, is a UI:UI-BACKEND-ERROR here, over the
frames that failed, with the restart CONTINUE."
  (flet ((fail (cause)
           (restart-case (error 'ui:ui-backend-error :backend backend :operation :frame
                                                     :cause cause)
             (continue ()
               :report "Leave this frame out."
               (return-from frame-call nil)))))
    (let ((kept (shiftf (session-failure session) nil)))
      (when kept (fail kept)))
    ;; an older call may still have been queued
    (when (and (eq session (backend-session backend))
               (member window (session-windows session))
               (drawable-p window))
      (handler-bind ((error #'fail))
        (draw-frame backend session window wait-p)))))

;;; ---- while a person drags the edge ----

(defun keep-failure (session cause)
  "CAUSE is the next frame's error, unless one waits already."
  (unless (session-failure session)
    (setf (session-failure session) cause)))

(defun watch-event (backend session event)
  "SDL's event watch, called when EVENT is queued and on the thread that does it. Windows and macOS
have a loop of their own while a person drags the edge, inside SDL's wait: here the new size is laid
out and drawn. No commit and no message; the loop takes the last size from the queue afterwards."
  (when (and (eq (getf event :event) :pixel-size-changed)
             ;; before anything is looked at that belongs to the UI thread
             (ui:backend-ui-thread-p backend)
             (not *working*)
             (eq session (backend-session backend))
             (not (session-stop-wanted-p session))
             (ui:ui-run-live-p (session-run session)))
    (let ((window (find (getf event :window-id) (session-windows session) :key #'window-id))
          (run (session-run session))
          (size (list (getf event :data1) (getf event :data2))))
      (when (and window
                 (window-applied window) ; before that the size is nobody's
                 (not (own-size-p window (first size) (second size))))
        (in-window (session window)
          (let ((input (impeller-event event :scale (core:rendered-backend-scale backend))))
            (when input
              (setf (session-work-start session) (get-internal-real-time))
              (handler-case
                  (let ((*in-watch* t))
                    (with-native-work
                      (core:rendered-input run (append input '(:live t)))
                      (note-size session window (first size) (second size))
                      (core:rendered-damage run) ; the frame shows it
                      (draw-frame backend session window t)))
                ;; nothing may be signalled here, below are SDL's frames
                (error (cause) (keep-failure session cause))))))))))
