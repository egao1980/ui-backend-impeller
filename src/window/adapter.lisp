(in-package #:ui-backend-impeller)

;;; The adapter of the platform, which gives the tree of a window to the system's assistive clients.
;;; This file says which platform has one, and no other names cl-stack-accesskit.

(defgeneric update-adapter (adapter function)
  (:documentation "Give the clients what FUNCTION answers, an update or NIL for no change. Nothing is
asked and nothing sent while no client is there. After a failure of the tree function that one is
called again, and FUNCTION is not."))

(defgeneric adapter-active-p (adapter)
  (:documentation "True while a client has the tree of ADAPTER. Any thread may ask."))

(defgeneric tell-focus (adapter focused-p)
  (:documentation "Tell ADAPTER whether its window has the keyboard. Windows knows without it."))

(defgeneric tell-bounds (adapter outer inner)
  (:documentation "Tell ADAPTER the place of its window on the screen with and without the frame, each
(X0 Y0 X1 Y1) in pixels. Only a program under X11 has to."))

(defgeneric free-adapter (adapter)
  (:documentation "Free ADAPTER while its window is still there."))

#+(or os-macosx linux (and os-windows x86-64))
(progn
  (defun window-number (window)
    "What AccessKit calls the SDL_Window WINDOW, an integer: its HWND or its NSWindow, 0 for none. On
Linux any number that is no other window's."
    #+linux (cffi:pointer-address window)
    #-linux (let ((handle (sdl3:window-native-handle window)))
              (if handle (cffi:pointer-address (getf handle :window)) 0)))

  (defun nothing-to-tell-p (condition)
    "True when CONDITION says that there is no adapter here at all, which is no failure: AccessKit has
none, or the package of cl-stack-accesskit has no library, as on macOS."
    (member (cl-stack-accesskit:accesskit-adapter-error-reason condition)
            '(:unsupported-platform #+os-macosx :library-missing)))

  (defun make-adapter (window &rest functions)
    "The adapter for the SDL_Window WINDOW, which was never shown, or NIL when this platform has
none. FUNCTIONS: the :TREE, :ACTION, :WANTED and :ERROR-FUNCTION of MAKE-ACCESSKIT-ADAPTER."
    (handler-bind ((cl-stack-accesskit:accesskit-adapter-error
                     (lambda (condition)
                       (when (nothing-to-tell-p condition) (continue condition)))))
      (apply #'cl-stack-accesskit:make-accesskit-adapter (window-number window) functions)))

  (defmethod update-adapter ((adapter cl-stack-accesskit:accesskit-adapter) function)
    (cl-stack-accesskit:update-accesskit-adapter adapter function))

  (defmethod adapter-active-p ((adapter cl-stack-accesskit:accesskit-adapter))
    (cl-stack-accesskit:accesskit-active-p adapter))

  (defmethod tell-focus ((adapter cl-stack-accesskit:accesskit-adapter) focused-p)
    (cl-stack-accesskit:update-accesskit-window-focus adapter focused-p))

  (defmethod tell-bounds ((adapter cl-stack-accesskit:accesskit-adapter) outer inner)
    (cl-stack-accesskit:update-accesskit-window-bounds adapter outer inner))

  (defmethod free-adapter ((adapter cl-stack-accesskit:accesskit-adapter))
    (cl-stack-accesskit:free-accesskit-adapter adapter)))

#-(or os-macosx linux (and os-windows x86-64))
(defun make-adapter (window &rest functions)
  "NIL: this platform has no adapter."
  (declare (ignore window functions))
  nil)
