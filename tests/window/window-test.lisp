(in-package #:ui-backend-impeller/tests)

;;; The window: its props, sizes and scale, SDL's events through the queue, clipboard, cursors and
;;; the system's appearance. Every window is hidden.

(defun display-scale (backend)
  "SDL's scale of the window's display, in the 96ths Windows counts in."
  (/ (round (* 96 (rational (sdl:sdl-get-window-display-scale (window:impeller-window backend)))))
     96))

(defun in-pixels (backend &rest units)
  (mapcar (lambda (length) (ceiling (* length (core:rendered-backend-scale backend)))) units))

(defun minimum-size (backend)
  (cffi:with-foreign-objects ((width :int) (height :int))
    (sdl:sdl-get-window-minimum-size (window:impeller-window backend) width height)
    (list (cffi:mem-ref width :int) (cffi:mem-ref height :int))))

(defun title (backend)
  (sdl:sdl-get-window-title (window:impeller-window backend)))

(deftest making-a-backend
  (let ((backend (window:make-impeller-backend)))
    (ok (typep backend 'window:impeller-backend))
    (ok (typep backend 'core:rendered-backend))
    (ok (typep (core:rendered-backend-host backend) 'window:impeller-host))
    (ok (eq (window:impeller-backend-visible-p backend) t))
    (ok (everything-gone-p backend) "making one opens nothing")
    (ok (eql (frames backend) 0))
    (ok (null (ui:backend-stop backend)) "stopping one that never started does nothing")
    #-darwin (ok (not (ui:backend-requires-main-thread-p backend)))))

(deftest-parametrize a-wrong-option
    ((options)
     ('(:visible :sometimes))
     ('(:scheme :blue))
     ('(:width 0))
     ('(:height "300"))
     ('(:frame-hook 42))
     ('(:images 42)))
  (ok (signals (apply #'window:make-impeller-backend options) 'type-error)))

(deftest an-open-window
  (with-session (run backend (label-program))
    (ok (cffi:pointerp (window:impeller-window backend)))
    (ok (ui:backend-ui-thread-p backend) "this is its UI thread")
    (ok (window-flag-p backend sdl:+sdl-window-hidden+))
    ;; Impeller draws with Metal on macOS and with OpenGL ES elsewhere
    (ok (window-flag-p backend #+darwin sdl:+sdl-window-metal+ #-darwin sdl:+sdl-window-opengl+))
    (ok (equal (title backend) "T"))
    (ok (= (core:rendered-backend-scale backend) (display-scale backend)))
    (ok (equal (window-size backend) (in-pixels backend 400 300)))
    (ok (equal (core:rendered-rectangle run '("main")) '(0 0 400 300)))
    (let ((resources (window:impeller-backend-resources backend)))
      (ok (equal (loop for name in '(:windows :gl-contexts :contexts :renderers)
                       collect (getf resources name))
                 '(1 #+darwin 0 #-darwin 1 1 1))))))

(deftest what-it-can-do
  (with-session (run backend (label-program))
    (let ((capabilities (ui:backend-capabilities backend)))
      (ok (eq (getf capabilities :capture) :image))
      (ok (getf capabilities :multiple-windows))
      (ok (not (getf capabilities :tray))))
    (ok (ui:backend-supports-p backend 'ui:tray))
    (ok (ui:backend-supports-p backend 'ui:button))
    (ok (subsetp '(:redraw :cursor :clipboard :appearance)
                 (core:host-capabilities (core:rendered-backend-host backend))))))

(deftest text-is-measured-with-real-fonts
  (with-session (run backend (label-program))
    ;; the fixed measurer gives every character one width
    (let ((measurer (core:rendered-backend-measurer backend)) (style (canvas:make-text-style :size 16)))
      (flet ((width (text)
               (canvas:with-text-layout (layout measurer text style)
                 (canvas:text-layout-width layout))))
        (ok (< (width "iiii") (width "WWWW")))))))

(deftest props-of-the-window
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:text "x" :key "x"))
                                       :key "main" :title (getf model :title)
                                       :min-width 200 :min-height 150
                                       :resizable (getf model :resizable)))
                          :init '(:title "One" :resizable t))))
    (with-session (run backend program)
      (ok (equal (title backend) "One"))
      (ok (equal (minimum-size backend) (in-pixels backend 200 150)))
      (ok (window-flag-p backend sdl:+sdl-window-resizable+))
      (send run '(:set :title "Привет, 日本"))
      (ok (equal (title backend) "Привет, 日本"))
      (send run '(:set :resizable nil))
      (ok (not (window-flag-p backend sdl:+sdl-window-resizable+))))))

(deftest the-program-sizes-the-window
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:text "x" :key "x"))
                                       :key "main" :title "T" :on-resize :resized
                                       :width (getf model :width) :height 240))
                          :init '(:width 320))))
    (with-session (run backend program :width nil :height nil)
      (ok (equal (window-size backend) (in-pixels backend 320 240)))
      (send run '(:set :width 480))
      (ok (equal (window-size backend) (in-pixels backend 480 240)))
      (ok (equal (core:rendered-rectangle run '("main")) '(0 0 480 240)))
      (ok (not (find :resized (program-log program)
                     :key (lambda (message) (if (consp message) (first message) message))))
          "its own size is not reported back"))))

(deftest a-window-without-a-size
  (with-session (run backend (label-program) :width nil :height nil)
    (destructuring-bind (x y width height) (core:rendered-rectangle run '("main"))
      (declare (ignore x y))
      (ok (equal (window-size backend) (in-pixels backend width height))))))

(deftest a-person-sizes-the-window
  ;; SDL calls its event watches inside SDL_SetWindowSize, as it does for each step of a drag
  ;; inside the system's own loop. So the path is the real one; the drag itself is not made here.
  (let ((program (program (lambda (model)
                            (declare (ignore model))
                            (ui:window (list (ui:text "x" :key "x"))
                                       :key "main" :title "T" :on-resize :resized)))))
    (with-session (run backend program)
      (let ((frames (frames backend)) (commit (ui:ui-run-commit run)))
        (destructuring-bind (width height) (in-pixels backend 500 350)
          (resize-window backend width height)
          (ok (> (frames backend) frames) "a frame in the new size, before the loop goes on")
          (ok (equal (cddr (core:rendered-rectangle run '("main"))) '(500 350)) "laid out")
          (ok (= (ui:ui-run-commit run) commit) "no commit there")
          (ok (null (program-log program)) "nor a message")
          (turn run)
          (ok (equal (program-log program) '((:resized 500 350))) "it is delivered once, later")
          (turn run)
          (ok (= (length (program-log program)) 1)))))))

(deftest one-os-window-shows-one-window-node
  (let ((program (program (lambda (model)
                            (declare (ignore model))
                            (list (ui:window (list (ui:text "1" :key "t")) :key "one" :title "One")
                                  (ui:window (list (ui:text "2" :key "t")) :key "two" :title "Two"))))))
    (with-session (run backend program)
      (ok (equal (title backend) "One"))
      (queue-key backend sdl:+sdlk-f6+)
      (turn run)
      (ok (equal (core:rendered-window run) '("two")))
      (ok (equal (title backend) "Two"))
      (ok (eql (getf (window:impeller-backend-resources backend) :windows) 1)))))

(deftest events-from-the-queue
  (let ((program (label-program)))
    (with-session (run backend program)
      (queue-key backend sdl:+sdlk-return+)
      (turn run)
      (ok (equal (program-log program) '(:pressed)) "Enter on the button that has the focus")
      (destructuring-bind (x y width height) (core:rendered-rectangle run '("main" "go"))
        (let* ((scale (core:rendered-backend-scale backend))
               (at (list :x (float (* scale (+ x (/ width 2))) 1.0)
                         :y (float (* scale (+ y (/ height 2))) 1.0)))
               (button '(:struct sdl:sdl-mouse-button-event)))
          (apply #'queue-event backend sdl:+sdl-event-mouse-motion+
                 '(:struct sdl:sdl-mouse-motion-event) at)
          (apply #'queue-event backend sdl:+sdl-event-mouse-button-down+ button
                 :button 1 :clicks 1 :down t at)
          (apply #'queue-event backend sdl:+sdl-event-mouse-button-up+ button
                 :button 1 :clicks 1 at)
          (turn run)
          (ok (equal (core:rendered-hover run) '("main" "go")))
          (ok (equal (program-log program) '(:pressed :pressed)) "a click"))))))

(deftest closing
  (testing "the program is asked"
    (let ((program (program (lambda (model)
                              (declare (ignore model))
                              (ui:window (list (ui:text "x" :key "x"))
                                         :key "main" :title "T" :on-close :closing)))))
      (with-session (run backend program)
        (queue-window-event backend sdl:+sdl-event-window-close-requested+)
        (queue-window-event backend sdl:+sdl-event-quit+)
        (turn run)
        (ok (equal (program-log program) '(:closing)))
        (ok (ui:ui-run-live-p run) "and may stay"))))
  (testing "with no handler the run ends"
    (with-session (run backend (label-program))
      (queue-window-event backend sdl:+sdl-event-window-close-requested+)
      (turn run)
      (ok (eq (ui:ui-run-state run) :done)))))

(deftest cursors
  (let ((program (window-of (ui:button "Go" :key "go" :on-click :go)
                            (ui:text-input "name" :key "name" :value "Ada"))))
    (with-session (run backend program)
      (flet ((cursor-over (key-path &optional (part :self))
               (destructuring-bind (x y width height) (core:rendered-rectangle run key-path part)
                 (core:rendered-input run (list :pointer-move :x (+ x (/ width 2))
                                                              :y (+ y (/ height 2)))))
               (cffi:pointer-address (sdl:sdl-get-cursor))))
        (let ((button (cursor-over '("main" "go")))
              (text (cursor-over '("main" "name") :control)))
          (ok (eq (core:rendered-cursor run) :text))
          (ok (/= button text))
          (ok (= (cursor-over '("main" "go")) button) "each shape is made once")
          (ok (<= 2 (getf (window:impeller-backend-resources backend) :cursors) 5)))))))

#+windows
(eval-when (:compile-toplevel :load-toplevel :execute)
  (cffi:load-foreign-library "user32.dll")
  (cffi:load-foreign-library "kernel32.dll"))

#+windows
(defun call-with-open-clipboard (function)
  "FUNCTION with the clipboard open for a window of this thread, which SetClipboardData needs."
  (let* ((null (cffi:null-pointer))
         (window (cffi:foreign-funcall "CreateWindowExA" :uint32 0 :string "STATIC" :pointer null
                                                         :uint32 0 :int 0 :int 0 :int 0 :int 0
                                       ;; HWND_MESSAGE: a window that is never seen
                                                         :pointer (cffi:make-pointer (ldb (byte 64 0) -3))
                                                         :pointer null :pointer null :pointer null :pointer)))
    (when (cffi:null-pointer-p window)
      (error "No window for the clipboard."))
    (unwind-protect
         (progn
           (unless (loop repeat 50
                           thereis (plusp (cffi:foreign-funcall "OpenClipboard" :pointer window :int))
                         do (sleep 1/50))
             (error "The clipboard stays busy."))
           (unwind-protect (funcall function)
             (cffi:foreign-funcall "CloseClipboard" :int)))
      (cffi:foreign-funcall "DestroyWindow" :pointer window :int))))

#+windows
(defun copied-format (format limit)
  "The bytes of the open clipboard's FORMAT, or NIL when they cannot be copied: a handle of GDI,
owner display, one of a private range, nothing rendered, or more than LIMIT bytes."
  (unless (or (member format '(2 3 9 14 #x80 #x82 #x83 #x8E)) (<= #x200 format #x3FF))
    (let* ((handle (cffi:foreign-funcall "GetClipboardData" :uint format :pointer))
           (size (if (cffi:null-pointer-p handle)
                     0
                     (cffi:foreign-funcall "GlobalSize" :pointer handle :size))))
      (when (<= 1 size limit)
        (let ((pointer (cffi:foreign-funcall "GlobalLock" :pointer handle :pointer)))
          (unless (cffi:null-pointer-p pointer)
            (unwind-protect
                 (let ((bytes (make-array size :element-type '(unsigned-byte 8))))
                   (dotimes (i size bytes)
                     (setf (aref bytes i) (cffi:mem-aref pointer :uint8 i))))
              (cffi:foreign-funcall "GlobalUnlock" :pointer handle :int))))))))

#+windows
(defun own-clipboard-p ()
  "True when this process wrote to the clipboard last."
  (let ((owner (cffi:foreign-funcall "GetClipboardOwner" :pointer)))
    (and (not (cffi:null-pointer-p owner))
         (cffi:with-foreign-object (process :uint32)
           (cffi:foreign-funcall "GetWindowThreadProcessId" :pointer owner :pointer process :uint32)
           (= (cffi:mem-ref process :uint32)
              (cffi:foreign-funcall "GetCurrentProcessId" :uint32))))))

#+windows
(defun clipboard-keeper ()
  "A function that puts back every format the clipboard has now, or NIL when one cannot be copied.
It does nothing when nobody has written since, or when somebody else wrote last. The contents are
only in the closure, so that no backtrace or failed assertion shows them."
  (let ((saved '()) (whole t) (sequence 0) (left (* 16 1024 1024)))
    (call-with-open-clipboard
     (lambda ()
       (loop for format = (cffi:foreign-funcall "EnumClipboardFormats" :uint 0 :uint)
               then (cffi:foreign-funcall "EnumClipboardFormats" :uint format :uint)
             until (zerop format)
             do (let ((bytes (copied-format format left)))
                  (unless bytes
                    (setf whole nil saved '())
                    (return))
                  (decf left (length bytes))
                  (push (cons format bytes) saved)))
       (setf whole (and whole (= (length saved) (cffi:foreign-funcall "CountClipboardFormats" :int)))
             saved (nreverse saved)
             sequence (cffi:foreign-funcall "GetClipboardSequenceNumber" :uint32))))
    (when whole
      (lambda ()
        (call-with-open-clipboard
         (lambda ()
           (when (and (/= sequence (cffi:foreign-funcall "GetClipboardSequenceNumber" :uint32))
                      (own-clipboard-p))
             (cffi:foreign-funcall "EmptyClipboard" :int)
             (let ((lost 0))
               (loop for (format . bytes) in saved
                     do (let* ((handle (cffi:foreign-funcall "GlobalAlloc" :uint 2 :size (length bytes)
                                                                           :pointer))
                               (pointer (cffi:foreign-funcall "GlobalLock" :pointer handle :pointer)))
                          (unless (cffi:null-pointer-p pointer)
                            (dotimes (i (length bytes))
                              (setf (cffi:mem-aref pointer :uint8 i) (aref bytes i)))
                            (cffi:foreign-funcall "GlobalUnlock" :pointer handle :int))
                          (when (or (cffi:null-pointer-p pointer)
                                    (cffi:null-pointer-p
                                     (cffi:foreign-funcall "SetClipboardData" :uint format
                                                                              :pointer handle :pointer)))
                            (cffi:foreign-funcall "GlobalFree" :pointer handle :pointer)
                            (incf lost))))
               (unless (zerop lost)
                 (error "~D formats of the clipboard could not be put back." lost))))))))))

(defun call-with-clipboard (function)
  "FUNCTION, and the person's clipboard back. SDL must be open. A clipboard that cannot be put back
is left alone and the case is skipped. On Windows all formats come back, elsewhere the text. The
case is skipped unless CL_STACK_UI_MAY_USE_CLIPBOARD is 1: elsewhere a copied picture would be lost
beside a text, and on Windows what the test writes may stay in the clipboard history."
  (flet ((text ()
           (let ((pointer (sdl:sdl-get-clipboard-text)))
             (unwind-protect (cffi:foreign-string-to-lisp pointer :encoding :utf-8)
               (sdl:sdl-free pointer)))))
    (unless (equal (uiop:getenv "CL_STACK_UI_MAY_USE_CLIPBOARD") "1")
      (skip "CL_STACK_UI_MAY_USE_CLIPBOARD is not 1")
      (return-from call-with-clipboard))
    #+windows
    (let ((put-back (clipboard-keeper)))
      (if put-back
          (unwind-protect
               (funcall function (lambda () (if (own-clipboard-p) (text) :written-by-somebody-else)))
            (funcall put-back))
          (skip "the clipboard holds something that cannot be put back")))
    #-windows
    (flet ((kinds ()
             (cffi:with-foreign-object (count :size)
               (let ((pointer (sdl:sdl-get-clipboard-mime-types count)))
                 (if (cffi:null-pointer-p pointer)
                     0
                     (prog1 (cffi:mem-ref count :size) (sdl:sdl-free pointer)))))))
      (let* ((had (sdl:sdl-has-clipboard-text)) (old (text)))
        (if (and (not had) (plusp (kinds)))
            (skip "the clipboard holds something that is not text")
            (unwind-protect (funcall function #'text)
              (sdl:sdl-set-clipboard-text old)))))))

(defun no-seat-p ()
  "True under a Wayland server with neither keyboard nor pointer. SDL must be open."
  (and (equal (sdl:sdl-get-current-video-driver) "wayland")
       (not (or (sdl:sdl-has-keyboard) (sdl:sdl-has-mouse)))))

(deftest the-clipboard
  (with-session (run backend (label-program))
    (if (no-seat-p)
        (skip "Wayland gives the clipboard to a program a person has touched, and there is no seat")
        (call-with-clipboard
         (lambda (sdl-text)
           (let ((text (format nil "ui3 Привет 日本 ~C" (code-char #x1D11E))))
             (ui:backend-clipboard-write backend text)
             (ok (equal (funcall sdl-text) text) "the system has it")
             (ok (equal (ui:backend-clipboard-read backend) text))
             (sdl:sdl-set-clipboard-text "from outside")
             (ok (equal (core:host-clipboard-text (core:rendered-backend-host backend))
                        "from outside"))
             (sdl:sdl-set-clipboard-text "")
             (ok (null (ui:backend-clipboard-read backend)) "no text is NIL")))))))

(deftest the-appearance
  (flet ((theme-changed (backend)
           (queue-event backend sdl:+sdl-event-system-theme-changed+
                        '(:struct sdl:sdl-window-event))))
    (testing "the system's"
      (with-session (run backend (label-program) :scheme :system)
        (let ((system (if (= (sdl:sdl-get-system-theme) sdl:+sdl-system-theme-dark+) :dark :light)))
          (ok (eq (core:rendered-backend-scheme backend) system))
          (theme-changed backend)
          (turn run)
          (ok (eq (core:rendered-backend-scheme backend) system)))))
    (dolist (scheme '(:light :dark))
      (testing (format nil "~(~A~), whatever the system says" scheme)
        (with-session (run backend (label-program) :scheme scheme)
          (ok (eq (core:rendered-backend-scheme backend) scheme))
          (theme-changed backend)
          (turn run)
          (ok (eq (core:rendered-backend-scheme backend) scheme)))))))
