(in-package #:ui-backend-impeller)

;;; Frames: when one is owed, drawing it, what it cost, and what becomes of an error.

(defun note-damage (session)
  "The core forgets the damage it tells, so a frame is owed from here on."
  (when (core:rendered-damage (session-run session))
    (setf (session-owed-p session) t)))

(defun drawable-p (session)
  "True when a frame is owed and there is something to draw it on. Until then the loop may sleep."
  (and (session-owed-p session) (not (session-minimised-p session)) (not (session-retry-p session))))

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

(defun draw-frame (backend session)
  "Draw the picture of the run on the window, whole. Then the hook. The frame is no longer owed,
also when it fails: the same picture is not tried again. When there is nothing to draw on it is
still owed, and no frame."
  (setf (session-owed-p session) nil)
  (begin-drawing (session-graphics session) (session-target session))
  (multiple-value-bind (width height) (note-pixels session)
    (when (and (plusp width) (plusp height))
      (let* ((run (session-run session))
             (hook (frame-hook backend))
             (picture (core:rendered-draw-list run))
             (updated (get-internal-real-time)))
        (if (draw-picture (session-graphics session) (session-renderer session)
                          (session-target session) picture
                          :scale (core:rendered-backend-scale backend) :width width :height height
                          :hidden-p (not (session-shown-p session)))
            (let ((drawn (get-internal-real-time)))
              (present-picture (session-graphics session) (session-target session) t)
              (let ((swapped (get-internal-real-time)))
                (setf (session-drawn-pixels session) (list width height))
                ;; it may stop the backend: nothing of SESSION is used after it
                (when hook (funcall hook run))
                (count-frame backend
                             :update (milliseconds (session-work-start session) updated)
                             :draw (milliseconds updated drawn)
                             :swap (milliseconds drawn swapped))))
            (setf (session-owed-p session) t
                  (session-retry-p session) t))))))

(defun frame-call (backend session)
  "What the queue of the run is given for a frame. An error of it, and one that was kept, is a
UI:UI-BACKEND-ERROR here, over the frames that failed, with the restart CONTINUE."
  (flet ((fail (cause)
           (restart-case (error 'ui:ui-backend-error :backend backend :operation :frame
                                                     :cause cause)
             (continue ()
               :report "Leave this frame out."
               (return-from frame-call nil)))))
    (let ((kept (shiftf (session-failure session) nil)))
      (when kept (fail kept)))
    ;; an older call may still have been queued
    (when (and (eq session (backend-session backend)) (drawable-p session))
      (handler-bind ((error #'fail))
        (draw-frame backend session)))))

;;; ---- while a person drags the edge ----

(defun keep-failure (session cause)
  "CAUSE is the next frame's error, unless one waits already."
  (unless (session-failure session)
    (setf (session-failure session) cause)))

(defun watch-event (backend session event)
  "SDL's event watch, called when EVENT is queued and on the thread that does it. Windows has a
loop of its own while a person drags the edge, inside SDL's wait: here the new size is laid out
and drawn. No commit and no message; the loop takes the last size from the queue afterwards."
  (when (and (eq (getf event :event) :pixel-size-changed)
             ;; before anything is looked at that belongs to the UI thread
             (ui:backend-ui-thread-p backend)
             (not *working*)
             (eq session (backend-session backend))
             (not (session-stop-wanted-p session))
             (eql (getf event :window-id) (session-window-id session))
             (ui:ui-run-live-p (session-run session)))
    (let* ((run (session-run session))
           (size (list (getf event :data1) (getf event :data2)))
           (input (impeller-event event :scale (core:rendered-backend-scale backend))))
      (when (and input
                 (session-applied session) ; before that the size is nobody's
                 (not (equal size (session-own-pixels session))))
        (setf (session-work-start session) (get-internal-real-time))
        (handler-case
            (let ((*in-watch* t))
              (with-native-work
                (core:rendered-input run (append input '(:live t)))
                (note-size session (first size) (second size))
                (core:rendered-damage run) ; the frame shows it
                (draw-frame backend session)))
          ;; nothing may be signalled here, below are SDL's frames
          (error (cause) (keep-failure session cause)))))))
