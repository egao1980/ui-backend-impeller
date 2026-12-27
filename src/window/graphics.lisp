(in-package #:ui-backend-impeller)

;;; What draws, and the one file that names OpenGL. The rest of the window calls these functions.

(defclass graphics ()
  ((gl-context :initform nil :accessor graphics-gl-context)
   (context :initform nil :accessor graphics-context :documentation "Impeller's."))
  (:documentation "What a session draws with."))

(defun gl-function (name)
  "The address of the GL function NAME of the current context."
  (sdl:sdl-gl-get-proc-address name))

(defun window-flags ()
  "The flags of the next window, so that it can be drawn on. It gets OpenGL ES 3.0 with a stencil
buffer of 8 bits and two buffers."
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

(defun begin-drawing (graphics window)
  "Make the GL context the current one, on WINDOW. SDL does nothing when it is already."
  (sdl3:check-sdl3-call (sdl:sdl-gl-make-current window (graphics-gl-context graphics))
                        "SDL_GL_MakeCurrent"))

(defun open-graphics (graphics window)
  "Make what GRAPHICS holds, with WINDOW as the first to be drawn on."
  (setf (graphics-gl-context graphics) (sdl3:check-sdl3-call (sdl:sdl-gl-create-context window)
                                                             "SDL_GL_CreateContext"))
  (begin-drawing graphics window)
  ;; a driver may refuse vertical sync; frames are only drawn when something changed
  (sdl:sdl-gl-set-swap-interval 1)
  (setf (graphics-context graphics) (impeller:make-opengl-es-context #'gl-function)))

(defun make-renderer (graphics)
  (renderer:make-impeller-renderer (graphics-context graphics) #'gl-function))

(defun draw-picture (renderer picture &key scale width height)
  "Draw PICTURE on the window that BEGIN-DRAWING was given, whole: Impeller clears what it draws
on. SCALE is the pixels of a unit, WIDTH and HEIGHT are the window's in pixels."
  (canvas:render-draw-list renderer picture 0 :scale scale :width width :height height))

(defun present-picture (window)
  "Show what was drawn on WINDOW."
  (sdl3:check-sdl3-call (sdl:sdl-gl-swap-window window) "SDL_GL_SwapWindow"))

(defun close-graphics (graphics)
  "Free what GRAPHICS holds. Its GL context has to be the current one until Impeller and the
framebuffers it leaves are gone."
  (call-each
   (list (lambda () (release ((graphics-context graphics) context)
                      (unwind-protect (cl-stack-impeller.ffi:impeller-context-release context)
                        (impeller:delete-leftover-framebuffers #'gl-function))))
         (lambda () (release ((graphics-gl-context graphics) context)
                      (sdl:sdl-gl-destroy-context context))))))
