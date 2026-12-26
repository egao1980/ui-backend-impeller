(in-package #:ui-backend-impeller)

;;; Open and close. Each thing goes into its slot as soon as it is there, so that CLOSE-SESSION
;;; ends a start that failed half way as it ends any other session.

(defun gl-function (name)
  "The address of the GL function NAME of the current context."
  (sdl:sdl-gl-get-proc-address name))

(defun make-current (session)
  "Make SESSION's GL context the current one. SDL does nothing when it is already."
  (sdl3:check-sdl3-call
   (sdl:sdl-gl-make-current (session-window session) (session-gl-context session))
   "SDL_GL_MakeCurrent"))

(defun ask-for-opengl-es ()
  "The next window gets OpenGL ES 3.0 with a stencil buffer of 8 bits and two buffers."
  (sdl:sdl-gl-reset-attributes)
  (loop for (attribute value)
          in `((,sdl:+sdl-gl-context-profile-mask+ ,sdl:+sdl-gl-context-profile-es+)
               (,sdl:+sdl-gl-context-major-version+ 3)
               (,sdl:+sdl-gl-context-minor-version+ 0)
               (,sdl:+sdl-gl-stencil-size+ 8)
               (,sdl:+sdl-gl-doublebuffer+ 1))
        do (sdl3:check-sdl3-call (sdl:sdl-gl-set-attribute attribute value)
                                 "SDL_GL_SetAttribute")))

(defun open-session (backend session)
  "Open SDL, a hidden window, its GL context, Impeller, the renderer and the adapter for assistive
clients, in this order."
  (setf (session-sdl-p session) (sdl3:open-sdl3))
  (when (session-sdl-p session)
    ;; SDL keeps the display awake, as a game wants it. A driver without this call may start too
    (sdl:sdl-enable-screen-saver))
  ;; the field draws what is composed, the system the list of candidates. SDL reads this once, when
  ;; text input is first turned on or off, and refuses it when the environment says something else
  (sdl:sdl-set-hint "SDL_IME_IMPLEMENTED_UI" "composition")
  (ask-for-opengl-es)
  (let ((window (sdl3:check-sdl3-call
                 ;; its size comes with the first commit
                 (sdl:sdl-create-window "" 640 480
                                        (logior sdl:+sdl-window-hidden+ sdl:+sdl-window-opengl+
                                                sdl:+sdl-window-high-pixel-density+))
                 "SDL_CreateWindow")))
    (setf (session-window session) window
          (session-window-id session) (sdl:sdl-get-window-id window)
          (session-pixels session) (multiple-value-list (sdl3:window-size-in-pixels window))
          (session-gl-context session) (sdl3:check-sdl3-call (sdl:sdl-gl-create-context window)
                                                             "SDL_GL_CreateContext"))
    (make-current session)
    ;; a driver may refuse vertical sync; frames are only drawn when something changed
    (sdl:sdl-gl-set-swap-interval 1)
    (setf (session-context session) (impeller:make-opengl-es-context #'gl-function)
          (session-renderer session) (renderer:make-impeller-renderer (session-context session)
                                                                      #'gl-function))
    (open-bridge backend session)
    ;; last: it never sees a session that is half open
    (setf (session-watch session)
          (sdl3:add-event-watch (lambda (event) (watch-event backend session event))))))

;;; ---- the end ----

(defmacro release ((place variable) &body body)
  "BODY with VARIABLE bound to what PLACE held, unless that is NIL. PLACE is empty before BODY
runs: after an error a thing may be left over, but nothing is freed twice."
  `(let ((,variable (shiftf ,place nil)))
     (when ,variable ,@body)))

(defun call-each (functions)
  "Call each of FUNCTIONS, also after an error in one."
  (when functions
    (unwind-protect (funcall (first functions))
      (call-each (rest functions)))))

(defun close-session (backend)
  "Free what BACKEND's session holds, in the one order that is safe after a translucent layer: the
GL context has to be current until Impeller and the framebuffers it leaves are gone. Does nothing
when no session is open."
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
        (lambda () (when (session-gl-context session) (make-current session)))
        (lambda () (release ((session-renderer session) renderer)
                     (renderer:release-impeller-renderer renderer)))
        (lambda () (release ((session-context session) context)
                     (unwind-protect (cl-stack-impeller.ffi:impeller-context-release context)
                       (impeller:delete-leftover-framebuffers #'gl-function))))
        (lambda () (release ((session-gl-context session) context)
                     (sdl:sdl-gl-destroy-context context)))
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
