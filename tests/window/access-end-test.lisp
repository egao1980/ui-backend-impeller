(in-package #:ui-backend-impeller/tests)

;;; The adapter's life and what is done about errors: made before the window is seen, gone on every
;;; way out, and no trouble of accessibility ends a program.

(defun left-behind (backend)
  "What is still there after the end of a run: nothing, NIL."
  (append (unless (everything-gone-p backend) '(:backend))
          (unless (eql (adapters backend) 0) '(:adapter))
          (unless (nothing-native-left-p) (cl-stack-accesskit:accesskit-live-counts))
          (unless (eq (told backend :state) :closed) '(:state))))

(deftest there-is-one-adapter-while-there-is-a-window
  (let ((backend (window:make-impeller-backend :visible nil)))
    (ok (eql (adapters backend) 0))
    (ok (equal (window:impeller-accessibility-statistics backend)
               '(:state :closed :trees 0 :updates 0 :requests 0 :refused 0 :dropped 0 :error nil))))
  (let ((kept nil))
    (with-session (run backend (label-program))
      (setf kept backend)
      (ok (eql (adapters backend) 1))
      (ask-for-the-tree backend)
      (send run '(:set :label "two")))
    (ok (null (left-behind kept)))
    (ok (eql (told kept :trees) 1) "the counts can still be read")
    (ok (eql (told kept :updates) 1))))

(deftest-parametrize no-way-out-leaves-an-adapter
    ((leave) :ids ("the-program-quits" "ui-stop" "the-window-is-closed")
     ((lambda (run backend) (declare (ignore backend)) (ui:ui-send :leave run)))
     ((lambda (run backend) (declare (ignore backend)) (ui:ui-stop run)))
     ((lambda (run backend)
        (on-ui (run) (queue-window-event backend sdl:+sdl-event-window-close-requested+)))))
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:button (getf model :label) :key "go"))
                                       :key "main" :title "T"))
                          :init '(:label "Go")
                          :update (lambda (model message)
                                    (if (eq message :leave) (values model :quit) model)))))
    (with-loop (run backend value program)
      (on-ui (run) (ask-for-the-tree backend))
      (settle run)
      (ok (eql (told backend :trees) 1))
      (funcall leave run backend)
      (funcall value)
      (ok (null (left-behind backend)))
      (ok (null (told backend :error))))))

(deftest an-error-of-the-program-leaves-no-adapter
  (dolist (when '(:at-once :later))
    (let ((backend (window:make-impeller-backend :visible nil))
          (program (program (lambda (model)
                              (when (or (eq when :at-once) (getf model :broken))
                                (error "the program is broken"))
                              (ui:window (list (ui:text "x" :key "x"))
                                         :key "main" :title "T")))))
      (ok (signals
              (unwind-protect
                   (let ((run (ui:make-ui-run program backend)))
                     (ui:ui-run-start run)
                     (turn run)
                     (ask-for-the-tree backend)
                     (send run '(:set :broken t)))
                (ui:backend-stop backend))
              'error)
          (format nil "~(~A~)" when))
      (ok (null (left-behind backend))))))

(deftest asked-while-it-stops
  (let ((backend nil))
    (call-with-asking (lambda (run it)
                        (declare (ignore run))
                        (setf backend it (asking-moment it) :stop))
                      nil)
    (ok (eql (times-asked backend) 1))
    (ok (null (told backend :error)))
    (ok (null (left-behind backend)))))

(deftest the-adapter-is-there-before-the-window-is-seen
  ;; shown without activation: the person's window keeps the focus
  (call-without-activation
   (lambda ()
     (sdl3:open-sdl3)
     (unwind-protect
          (let* ((seen '())
                 (backend (window:make-impeller-backend :visible t :width 200 :height 150))
                 (watch (sdl3:add-event-watch
                         (lambda (event)
                           (when (and (eq (getf event :type) :window) (eq (getf event :event) :shown))
                             (push (adapters backend) seen)))))
                 (run (ui:make-ui-run (label-program) backend)))
            (unwind-protect (progn (ui:ui-run-start run) (turn run))
              (ui:backend-stop backend)
              (sdl3:remove-event-watch watch))
            (ok (equal seen '(1))))
       (sdl3:close-sdl3)))))

(deftest two-sessions-with-a-client
  (dotimes (i 2)
    (let ((kept nil) (program (label-program)))
      (with-client (run backend value program)
        (setf kept backend)
        (find-element "go" "Button" "Go")
        (act run "invoke" "go")
        (ok (equal (program-log program) '(:pressed)))
        (ui:ui-stop run)
        (funcall value)
        (ok (equal (ask "get" "go" "Name") '(:error "ElementNotAvailable"))))
      (ok (null (left-behind kept))))))

(deftest the-window-closes-while-a-client-asks
  (dotimes (i 3)
    (with-client (run backend value (label-program))
      (find-element "go" "Button" "Go")
      (send-command "storm" "go" "500")
      (sleep (/ i 100))
      (ui:ui-stop run)
      (funcall value)
      (ok (typep (take-answer) '(integer 0 500)) "each read answered or said that it is gone")
      (ok (null (left-behind backend)))
      (ok (null (told backend :error))))))

(deftest nothing-is-performed-after-the-stop
  (let ((program (label-program)))
    (with-client (run backend value program)
      (find-element "go" "Button" "Go")
      (call-while-blocked (lambda ()
                            (ok (eq (ask "invoke" "go") t))
                            (ui:ui-stop run))
                          run)
      (funcall value)
      (ok (null (program-log program)))
      (ok (eql (told backend :requests) 0))
      (ok (eql (told backend :dropped) 1))
      (ok (null (left-behind backend))))))

;;; ---- errors ----

(defmacro with-warnings-in ((warnings) &body body)
  "BODY; WARNINGS collects the texts of its warnings, oldest first. An error that reaches a handler
of the program outside fails the case."
  `(let ((,warnings '()))
     (handler-bind ((warning (lambda (condition)
                               (setf ,warnings (append ,warnings (list (princ-to-string condition))))
                               (muffle-warning condition))))
       ,@body)))

(deftest an-adapter-that-cannot-be-made
  ;; a second adapter on one window is refused: the case makes the first while the backend starts
  (sdl3:open-sdl3)
  (unwind-protect
       (let* ((rival nil)
              (watch (sdl3:add-event-watch
                      (lambda (event)
                        (let ((window (and (null rival) (getf event :window-id)
                                           (sdl:sdl-get-window-from-id (getf event :window-id)))))
                          (when (and window (not (cffi:null-pointer-p window)))
                            (setf rival
                                  (cl-stack-accesskit:make-accesskit-adapter
                                   (cffi:pointer-address
                                    (sdl:sdl-get-pointer-property
                                     (sdl:sdl-get-window-properties window)
                                     "SDL.window.win32.hwnd" (cffi:null-pointer)))
                                   :tree (constantly nil) :action #'identity))))))))
         (unwind-protect
              (with-warnings-in (warnings)
                (let ((program (label-program)))
                  (with-session (run backend program)
                    (ok rival "the case has its adapter")
                    (ok (eq (told backend :state) :failed))
                    (ok (typep (told backend :error) 'cl-stack-accesskit:accesskit-adapter-error))
                    (ok (eql (adapters backend) 0))
                    (send run '(:set :label "two"))
                    (ok (equal (ui:ui-model run) '(:label "two")) "the program runs")
                    (ok (plusp (frames backend)))
                    (ok (eql (length warnings) 1) "told once"))))
           (when rival (cl-stack-accesskit:free-accesskit-adapter rival))
           (sdl3:remove-event-watch watch)))
    (sdl3:close-sdl3))
  (ok (nothing-native-left-p)))

(defun call-with-a-broken-text (function)
  "FUNCTION on a text whose name cannot be asked for: the core signals when it makes its node."
  (let* ((text (ui:text "geheim" :key "label"))
         (method (eval `(defmethod ui:node-name ((node (eql ',text)))
                          (error "no name for geheim")))))
    (unwind-protect (funcall function text)
      (remove-method #'ui:node-name method))))

(defun broken-program (broken &rest model)
  (program (lambda (model)
             (ui:window (list (if (getf model :broken) broken (ui:text "well" :key "label"))
                              (ui:button (getf model :button) :key "go"))
                        :key "main" :title "T"))
           :init (append model '(:button "Go"))))

(deftest-parametrize a-tree-that-cannot-be-made-ends-nothing
    ((broken-first) :ids ("at-the-first-question" "in-an-update")
     (t)
     (nil))
  (call-with-a-broken-text
   (lambda (broken)
     (with-warnings-in (warnings)
       (with-session (run backend (broken-program broken :broken broken-first))
         (flet ((given () (+ (told backend :trees) (told backend :updates))))
           (ask-for-the-tree backend)
           (unless broken-first
             (ok (eql (given) 1))
             (ok (null (told backend :error)))
             (send run '(:set :broken t)))
           (ok (typep (told backend :error) 'error) "kept")
           (send run '(:set :button "Stay"))
           (send run '(:set :button "Away"))
           (ok (ui:ui-run-live-p run) "the program goes on")
           (ok (eql (length warnings) 1) "told once")
           (ng (search "geheim" (format nil "~{~A~}" warnings)) "with no text of the program")
           (let ((given (given)))
             (send run '(:set :broken nil))
             (ok (eql (given) (1+ given)) "it is given as soon as it can be made")
             (send run '(:set :button "Go"))
             (ok (eql (given) (+ given 2)) "and updates after it")
             (ok (told backend :error) "the error can still be read"))))))))

(deftest nothing-is-lost-with-a-failed-update
  (call-with-a-broken-text
   (lambda (broken)
     (with-client (run backend value (broken-program broken))
       (flet ((tell (key value)
                (on-ui (run) (ui:ui-send (list :set key value) run))
                (settle run)))
         (tell :broken t)
         (tell :button "Away")
         (ok (told backend :error))
         (ok (equal (shown-tree) '("Window" "T" ("Text" "well") ("Button" "Go")))
             "the client keeps what it was given last")
         (tell :broken nil)
         (ok (equal (shown-tree) '("Window" "T" ("Text" "well") ("Button" "Away")))))))))

(deftest a-broken-tree-does-not-keep-the-loop-awake
  (call-with-a-broken-text
   (lambda (broken)
     (with-loop (run backend value (broken-program broken :broken t))
       (on-ui (run) (handler-bind ((warning #'muffle-warning)) (ask-for-the-tree backend)))
       (settle run)
       (ok (told backend :error))
       (let ((wakes (wakes backend)))
         (sleep 1)
         (ok (<= (- (wakes backend) wakes) 5)))))))
