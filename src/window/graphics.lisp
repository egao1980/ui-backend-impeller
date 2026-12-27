(in-package #:ui-backend-impeller)

;;; What draws, and the one file that names OpenGL, EGL or Metal. The rest of the window calls
;;; these functions. Both kinds are compiled everywhere, so that a change to one is seen to fit the
;;; other; MAKE-GRAPHICS alone says which one a platform has.

(defclass graphics ()
  ((context :initform nil :accessor graphics-context :documentation "Impeller's."))
  (:documentation "What a session draws with, once for all its windows."))

(defclass target ()
  ((window :initarg :window :reader target-window :documentation "The SDL_Window."))
  (:documentation "What a frame of one window is drawn into. With OpenGL ES the window's own
framebuffer."))

(defgeneric window-flags (graphics)
  (:documentation "SDL's flags for the next window, so that GRAPHICS can draw on it."))

(defgeneric open-graphics (graphics window)
  (:documentation "Make what GRAPHICS holds. WINDOW, an SDL_Window, may go before GRAPHICS."))

(defgeneric graphics-interface (graphics)
  (:documentation "What Impeller and the renderer are told of GRAPHICS."))

(defgeneric count-gl-contexts (graphics)
  (:method ((graphics graphics)) 0))

(defgeneric make-target (graphics window)
  (:documentation "The target of WINDOW, to be freed with FREE-TARGET before the window.")
  (:method ((graphics graphics) window) (make-instance 'target :window window)))

(defgeneric free-target (target)
  (:method ((target target))))

(defgeneric begin-drawing (graphics target)
  (:documentation "From here on GRAPHICS works for TARGET. To be called before anything is drawn, read
back or freed.")
  (:method ((graphics graphics) target) (declare (ignore target))))

(defgeneric draw-picture (graphics renderer target picture &key scale width height hidden-p)
  (:documentation "Draw PICTURE on TARGET, whole: Impeller clears what it draws on -> false when
there is nothing to draw on now, and the frame is still owed. SCALE is the pixels of a unit, WIDTH and
HEIGHT are the window's in pixels. HIDDEN-P: nobody can see the window."))

(defgeneric present-picture (graphics target wait-p)
  (:documentation "Show what DRAW-PICTURE drew; with WAIT-P when the display is ready for it."))

(defgeneric close-graphics (graphics)
  (:documentation "Free what GRAPHICS holds, after the renderer. Its last target is still drawn on."))

(defun make-renderer (graphics)
  (renderer:make-impeller-renderer (graphics-context graphics) (graphics-interface graphics)))

(defun picture-image (renderer picture &key scale width height)
  "PICTURE as an image of WIDTH by HEIGHT pixels, SCALE pixels a unit. It needs no window."
  (impeller:with-metal-autorelease-pool
    ;; exact quotients: times SCALE they are the pixels again
    (renderer:render-draw-list-image renderer picture (/ width scale) (/ height scale)
                                     :scale scale)))

;;; ---- OpenGL ES ----

(defclass opengl-graphics (graphics)
  ((gl-context :initform nil :accessor graphics-gl-context)
   (waiting :initform nil :accessor graphics-waiting
            :documentation "The target whose swap was told last whether to wait, and what: (TARGET .
WAIT-P). Some systems keep it with the context and some with the window.")))

(defun gl-function (name)
  "The address of the GL function NAME of the current context."
  (sdl:sdl-gl-get-proc-address name))

(defmethod graphics-interface ((graphics opengl-graphics)) #'gl-function)

(defmethod count-gl-contexts ((graphics opengl-graphics))
  (if (graphics-gl-context graphics) 1 0))

(defmethod window-flags ((graphics opengl-graphics))
  "OpenGL ES 3.0 with a stencil buffer of 8 bits and two buffers."
  (sdl:sdl-gl-reset-attributes)
  (loop for (attribute value)
          in `((,sdl:+sdl-gl-context-profile-mask+ ,sdl:+sdl-gl-context-profile-es+)
               (,sdl:+sdl-gl-context-major-version+ 3)
               (,sdl:+sdl-gl-context-minor-version+ 0)
               (,sdl:+sdl-gl-stencil-size+ 8)
               (,sdl:+sdl-gl-doublebuffer+ 1))
        do (sdl3:check-sdl3-call (sdl:sdl-gl-set-attribute attribute value)
                                 "SDL_GL_SetAttribute"))
  sdl:+sdl-window-opengl+)

(defun make-current (graphics window)
  "Make the GL context the current one, on WINDOW. SDL does nothing when it is already."
  (sdl3:check-sdl3-call (sdl:sdl-gl-make-current window (graphics-gl-context graphics))
                        "SDL_GL_MakeCurrent"))

(defmethod open-graphics ((graphics opengl-graphics) window)
  (setf (graphics-gl-context graphics) (sdl3:check-sdl3-call (sdl:sdl-gl-create-context window)
                                                             "SDL_GL_CreateContext"))
  (make-current graphics window)
  (setf (graphics-context graphics) (impeller:make-impeller-context (graphics-interface graphics))))

(defmethod begin-drawing ((graphics opengl-graphics) target)
  (make-current graphics (target-window target)))

(defgeneric draws-covered-p (graphics)
  (:documentation "True when a window of which nothing can be seen can be drawn on."))

(defmethod draws-covered-p ((graphics opengl-graphics)) t)

(defmethod draw-picture ((graphics opengl-graphics) renderer target picture
                         &key scale width height hidden-p)
  (declare (ignore target hidden-p))
  (canvas:render-draw-list renderer picture 0 :scale scale :width width :height height)
  t)

(defmethod present-picture ((graphics opengl-graphics) target wait-p)
  (let ((before (graphics-waiting graphics)))
    (unless (and before (eq (car before) target) (eq (cdr before) wait-p))
      ;; a driver may refuse vertical sync; frames are only drawn when something changed
      (sdl:sdl-gl-set-swap-interval (if wait-p 1 0))
      (setf (graphics-waiting graphics) (cons target wait-p))))
  (sdl3:check-sdl3-call (sdl:sdl-gl-swap-window (target-window target)) "SDL_GL_SwapWindow"))

(defmethod close-graphics ((graphics opengl-graphics))
  (call-each
   (list (lambda () (release ((graphics-context graphics) context)
                      (unwind-protect (cl-stack-impeller.ffi:impeller-context-release context)
                        (impeller:delete-leftover-framebuffers #'gl-function))))
         (lambda () (release ((graphics-gl-context graphics) context)
                      (sdl:sdl-gl-destroy-context context))))))

;;; ---- Metal ----

(defclass metal-graphics (graphics) ())

(defclass metal-target (target)
  ((view :initarg :view :accessor target-view :documentation "SDL's, with a CAMetalLayer in it.")
   (bare-p :initform nil :accessor target-bare-p
           :documentation "True when the layer of a hidden window had nothing to draw on. Asking it
again may take a second.")))

(defmethod graphics-interface ((graphics metal-graphics)) :metal)

(defmethod window-flags ((graphics metal-graphics)) sdl:+sdl-window-metal+)

(defmethod open-graphics ((graphics metal-graphics) window)
  (declare (ignore window))
  (setf (graphics-context graphics) (impeller:make-impeller-context (graphics-interface graphics))))

(defmethod make-target ((graphics metal-graphics) window)
  (make-instance 'metal-target :window window :view (sdl3:create-metal-view window)))

(defmethod free-target ((target metal-target))
  (release ((target-view target) view) (sdl3:destroy-metal-view view)))

(defmethod draws-covered-p ((graphics metal-graphics))
  "Its layer has no drawable then."
  nil)

(defmethod draw-picture ((graphics metal-graphics) renderer target picture
                         &key scale width height hidden-p)
  (flet ((draw-on-layer ()
           (impeller:with-metal-autorelease-pool
             (nth-value 1 (canvas:render-draw-list
                           renderer picture
                           (renderer:metal-layer (sdl3:metal-view-layer (target-view target)))
                           :scale scale :width width :height height)))))
    (cond ((and (not (and hidden-p (target-bare-p target))) (draw-on-layer))
           (setf (target-bare-p target) nil)
           t)
          (hidden-p
           ;; the frame is drawn as any other, for the hook and for what it costs
           (setf (target-bare-p target) t)
           (picture-image renderer picture :scale scale :width width :height height)
           t))))

(defmethod present-picture ((graphics metal-graphics) target wait-p)
  "It was presented with the drawing."
  (declare (ignore target wait-p)))

(defmethod close-graphics ((graphics metal-graphics))
  (release ((graphics-context graphics) context)
    (impeller:with-metal-autorelease-pool
      (cl-stack-impeller.ffi:impeller-context-release context))))

;;; ---- which one ----

(defun make-graphics ()
  "What this platform draws with; nothing is opened yet. To be called before SDL is opened."
  ;; EGL under X11 as under Wayland, so that there is one path. SDL reads it with its video driver
  #+linux (sdl:sdl-set-hint "SDL_VIDEO_FORCE_EGL" "1")
  (make-instance #+os-macosx 'metal-graphics #-os-macosx 'opengl-graphics))
