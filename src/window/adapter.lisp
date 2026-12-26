(in-package #:ui-backend-impeller)

;;; The adapter of the platform, which gives the tree of a window to the system's assistive clients.
;;; This file says which platform has one, and no other names cl-stack-accesskit.

(defgeneric update-adapter (adapter function)
  (:documentation "Give the clients what FUNCTION answers, an update or NIL for no change. Nothing is
asked and nothing sent while no client is there. After a failure of the tree function that one is
called again, and FUNCTION is not."))

(defgeneric free-adapter (adapter)
  (:documentation "Free ADAPTER while its window is still there."))

#+(and os-windows x86-64)
(progn
  (defun native-window (window)
    "The HWND of the SDL_Window WINDOW, an integer."
    (cffi:pointer-address
     (sdl:sdl-get-pointer-property (sdl:sdl-get-window-properties window)
                                   "SDL.window.win32.hwnd" (cffi:null-pointer))))

  (defun make-adapter (window &rest functions)
    "The adapter for the SDL_Window WINDOW, which was never shown, or NIL when this platform has
none. FUNCTIONS: the :TREE, :ACTION and :ERROR-FUNCTION of MAKE-ACCESSKIT-ADAPTER."
    (apply #'cl-stack-accesskit:make-accesskit-adapter (native-window window) functions))

  (defmethod update-adapter ((adapter cl-stack-accesskit:accesskit-adapter) function)
    (cl-stack-accesskit:update-accesskit-adapter adapter function))

  (defmethod free-adapter ((adapter cl-stack-accesskit:accesskit-adapter))
    (cl-stack-accesskit:free-accesskit-adapter adapter)))

#-(and os-windows x86-64)
(defun make-adapter (window &rest functions)
  "NIL: this platform has no adapter."
  (declare (ignore window functions))
  nil)
