(in-package #:ui-backend-impeller/tests)

;;; A client that asks while no window of the program shows.

(defun only-window ()
  "The one window SDL has, also when it is no node's."
  (let ((windows (loop for id from 1 to 1000
                       for window = (sdl:sdl-get-window-from-id id)
                       unless (cffi:null-pointer-p window) collect window)))
    (assert (null (rest windows)))
    (first windows)))

(defun ask-window-for-the-tree (window)
  "ASK-FOR-THE-TREE of an SDL_Window."
  (sdl3:with-sdl3-float-traps
      (user32 "SendMessageW" :int64
              :pointer (sdl:sdl-get-pointer-property (sdl:sdl-get-window-properties window)
                                                     "SDL.window.win32.hwnd" (cffi:null-pointer))
              :uint32 #x3D :uint64 0 :int64 -25)))

(deftest a-client-that-asked-before-the-window
  (let ((program (program (lambda (model)
                            (list (ui:window (list (ui:text "t"))
                                             :key "main" :title "T"
                                             :visible (and (getf model :show) t)))))))
    (with-session (run backend program :windows :all)
      (ok (null (core:rendered-windows run)) "no node shows")
      (ask-window-for-the-tree (only-window))
      (turn run)
      (ok (eql (told backend :trees) 0))
      ;; it is owed and there is nothing to send: the loop sleeps
      (let ((wakes (wakes backend)))
        (sdl3:push-user-event)
        (ui:backend-wait backend run 1)
        (ok (= (wakes backend) (1+ wakes))))
      (send run '(:set :show t))
      (ok (plusp (+ (told backend :trees) (told backend :updates))))
      (ok (null (told backend :error))))))
