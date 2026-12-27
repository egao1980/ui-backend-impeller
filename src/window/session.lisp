(in-package #:ui-backend-impeller)

;;; Open and close. Each thing goes into its slot as soon as it is there, so that CLOSE-SESSION
;;; ends a start that failed half way as it ends any other session.

(defun open-window (backend session)
  "One more window after SESSION's others, hidden, with its target and its adapter for assistive
clients."
  (let* ((graphics (session-graphics session))
         (first-p (null (session-windows session)))
         (pointer (sdl3:check-sdl3-call
                   ;; its size comes with the first commit
                   (sdl:sdl-create-window "" 640 480
                                          (logior sdl:+sdl-window-hidden+ (window-flags graphics)
                                                  sdl:+sdl-window-high-pixel-density+))
                   "SDL_CreateWindow"))
         (window (make-instance 'os-window :pointer pointer :id (sdl:sdl-get-window-id pointer)))
         (open-p nil))
    (setf (session-windows session) (append (session-windows session) (list window)))
    (unwind-protect
         (progn
           (setf (window-pixels window) (multiple-value-list (sdl3:window-size-in-pixels pointer)))
           (when first-p (open-graphics graphics pointer))
           (setf (window-target window) (make-target graphics pointer))
           (open-bridge backend session window)
           (setf open-p t))
      ;; the first is CLOSE-SESSION's, which frees what draws while there is a window
      (unless (or open-p first-p) (close-window backend session window)))
    window))

(defun leave-window (backend window)
  "End what has to end while WINDOW is there."
  (call-each
   (list (lambda () (close-bridge backend (window-bridge window)))
         ;; Windows wants its input scope back
         (lambda () (when (sdl3:text-input-active-p (window-pointer window))
                      (sdl3:stop-text-input (window-pointer window)))))))

(defun free-window-target (window)
  (release ((window-target window) target) (free-target target)))

(defun close-window (backend session window)
  "Free WINDOW, which is not the last one, while the session goes on."
  (let ((other (find-if #'window-target (remove window (session-windows session)))))
    (call-each
     (list (lambda () (leave-window backend window))
           (lambda () (setf (session-windows session) (remove window (session-windows session))))
           (lambda () (when other (begin-drawing (session-graphics session) (window-target other))))
           (lambda () (free-window-target window))
           (lambda () (sdl:sdl-destroy-window (window-pointer window)))))))

(defun open-session (backend session)
  "Open SDL, a hidden window with what draws on it, and the renderer, in this order."
  (setf (session-graphics session) (make-graphics)
        (session-sdl-p session) (sdl3:open-sdl3))
  (when (session-sdl-p session)
    ;; SDL keeps the display awake, as a game wants it. A driver without this call may start too
    (sdl:sdl-enable-screen-saver))
  ;; the field draws what is composed, the system the list of candidates. SDL reads this once, when
  ;; text input is first turned on or off, and refuses it when the environment says something else
  (sdl:sdl-set-hint "SDL_IME_IMPLEMENTED_UI" "composition")
  ;; the program says when it ends, not the last tray
  (sdl:sdl-set-hint "SDL_QUIT_ON_LAST_WINDOW_CLOSE" "0")
  (open-window backend session)
  (setf (session-renderer session) (make-renderer (session-graphics session))
        ;; last: it never sees a session that is half open
        (session-watch session)
        (sdl3:add-event-watch (lambda (event) (watch-event backend session event)))))

;;; ---- the end ----

(defun close-session (backend)
  "Free what BACKEND's session holds, in the one order that is safe after a translucent layer. Does
nothing when no session is open."
  (let ((session (backend-session backend)))
    (when session
      ;; from here on no other thread calls SDL
      (bt:with-lock-held ((session-wake-lock session))
        (setf (session-accepting-p session) nil))
      (flet ((each-window (function)
               (call-each (mapcar (lambda (window) (lambda () (funcall function window)))
                                  (session-windows session)))))
        (call-each
         (list
          (lambda () (release ((session-watch session) token) (sdl3:remove-event-watch token)))
          (lambda () (close-trays session))
          (lambda () (each-window (lambda (window) (leave-window backend window))))
          (lambda () (let ((window (find-if #'window-target (session-windows session))))
                       (when window
                         (begin-drawing (session-graphics session) (window-target window)))))
          (lambda () (release ((session-renderer session) renderer)
                       (renderer:release-impeller-renderer renderer)))
          (lambda () (each-window #'free-window-target))
          (lambda () (release ((session-graphics session) graphics) (close-graphics graphics)))
          (lambda () (loop while (session-cursors session)
                           do (sdl:sdl-destroy-cursor (cdr (pop (session-cursors session))))))
          (lambda () (loop while (session-windows session)
                           do (sdl:sdl-destroy-window (window-pointer (pop (session-windows session))))))
          (lambda () (when (shiftf (session-sdl-p session) nil) (sdl3:close-sdl3)))
          (lambda () (setf (backend-session backend) nil))
          ;; a person's size is not the next window's
          (lambda () (reinitialize-instance backend :width (made-width backend)
                                                    :height (made-height backend)))))))))

(defmethod ui:backend-start ((backend impeller-backend) run)
  (when (backend-session backend)
    ;; before anything is touched: the window that is open belongs to another run
    (error 'ui:ui-backend-error
           :backend backend :operation 'ui:backend-start
           :cause (make-condition 'simple-error
                                  :format-control "a run is open on this backend already")))
  (let ((session (make-instance 'session :run run :many-p (many-windows-p backend))) (started-p nil))
    (setf (backend-session backend) session)
    (with-native-work
      (unwind-protect
           (handler-case (progn (open-session backend session)
                                ;; the core asks the host again, which has its window now
                                (call-next-method)
                                (setf started-p t))
             (error (cause)
               ;; also when closing fails as well, it is CAUSE that is told
               (unwind-protect (close-session backend)
                 (error 'ui:ui-backend-error :backend backend :operation 'ui:backend-start
                                             :cause cause))))
        (unless started-p (close-session backend)))))
  backend)

(defmethod ui:backend-stop ((backend impeller-backend))
  (let ((session (backend-session backend)))
    (cond ((null session))
          ;; SDL goes through its watches: the next turn or the next stop closes it
          (*in-watch* (setf (session-stop-wanted-p session) t))
          (t (ui:check-ui-thread (session-run session) 'ui:backend-stop)
             (with-native-work (close-session backend))))
    (call-next-method)
    nil))
