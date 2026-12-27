(in-package #:ui-backend-impeller)

;;; Open and close. Each thing goes into its slot as soon as it is there, so that CLOSE-SESSION
;;; ends a start that failed half way as it ends any other session.

(defun open-session (backend session)
  "Open SDL, a hidden window, what draws, the renderer and the adapter for assistive clients, in
this order."
  (let ((graphics (make-graphics)))
    (setf (session-graphics session) graphics
          (session-sdl-p session) (sdl3:open-sdl3))
    (when (session-sdl-p session)
      ;; SDL keeps the display awake, as a game wants it. A driver without this call may start too
      (sdl:sdl-enable-screen-saver))
    ;; the field draws what is composed, the system the list of candidates. SDL reads this once, when
    ;; text input is first turned on or off, and refuses it when the environment says something else
    (sdl:sdl-set-hint "SDL_IME_IMPLEMENTED_UI" "composition")
    (let ((window (sdl3:check-sdl3-call
                   ;; its size comes with the first commit
                   (sdl:sdl-create-window "" 640 480
                                          (logior sdl:+sdl-window-hidden+ (window-flags graphics)
                                                  sdl:+sdl-window-high-pixel-density+))
                   "SDL_CreateWindow")))
      (setf (session-window session) window
            (session-window-id session) (sdl:sdl-get-window-id window)
            (session-pixels session) (multiple-value-list (sdl3:window-size-in-pixels window)))
      (open-graphics graphics window)
      (setf (session-target session) (make-target graphics window)
            (session-renderer session) (make-renderer graphics))
      (open-bridge backend session)
      ;; last: it never sees a session that is half open
      (setf (session-watch session)
            (sdl3:add-event-watch (lambda (event) (watch-event backend session event)))))))

;;; ---- the end ----

(defun close-session (backend)
  "Free what BACKEND's session holds, in the one order that is safe after a translucent layer. Does
nothing when no session is open."
  (let ((session (backend-session backend)))
    (when session
      ;; from here on no other thread calls SDL
      (bt:with-lock-held ((session-wake-lock session))
        (setf (session-accepting-p session) nil))
      (call-each
       (list
        (lambda () (release ((session-watch session) token) (sdl3:remove-event-watch token)))
        (lambda () (close-bridge backend (session-bridge session)))
        ;; Windows wants its input scope back while there is a window
        (lambda () (let ((window (session-window session)))
                     (when (and window (sdl3:text-input-active-p window))
                       (sdl3:stop-text-input window))))
        (lambda () (when (session-target session)
                     (begin-drawing (session-graphics session) (session-target session))))
        (lambda () (release ((session-renderer session) renderer)
                     (renderer:release-impeller-renderer renderer)))
        (lambda () (release ((session-target session) target) (free-target target)))
        (lambda () (release ((session-graphics session) graphics) (close-graphics graphics)))
        (lambda () (loop while (session-cursors session)
                         do (sdl:sdl-destroy-cursor (cdr (pop (session-cursors session))))))
        (lambda () (release ((session-window session) window) (sdl:sdl-destroy-window window)))
        (lambda () (when (shiftf (session-sdl-p session) nil) (sdl3:close-sdl3)))
        (lambda () (setf (backend-session backend) nil))
        ;; a person's size is not the next window's
        (lambda () (reinitialize-instance backend :width (made-width backend)
                                                  :height (made-height backend))))))))

(defmethod ui:backend-start ((backend impeller-backend) run)
  (when (backend-session backend)
    ;; before anything is touched: the window that is open belongs to another run
    (error 'ui:ui-backend-error
           :backend backend :operation 'ui:backend-start
           :cause (make-condition 'simple-error
                                  :format-control "a run is open on this backend already")))
  (let ((session (make-instance 'session :run run)) (started-p nil))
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
