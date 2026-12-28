(in-package #:ui-backend-impeller/tests)

;;; Enter pressed while the program is busy waits in SDL's queue, behind the frame that shows the
;;; next question. It is no answer to it.

(deftest a-press-while-the-program-is-busy
  (let* ((queue nil) (answers '())
         (program (program
                   (lambda (model)
                     (list (ui:window
                            (list (ui:alert (format nil "Remove ~A?" (getf model :number 1))
                                            :key "alert"
                                            :buttons '(("No" . (:answer :no)) ("Yes" . (:answer :yes)))))
                            :key "main" :title "T")))
                   :update (lambda (model message)
                             (let ((number (getf model :number 1)))
                               (push (list number (second message)) answers)
                               (when queue (funcall (shiftf queue nil)))
                               (list :number (1+ number)))))))
    (with-session (run backend program)
      (flet ((enter () (queue-key backend sdl:+sdlk-return+)))
        (setf queue #'enter)
        (enter)
        (turn run)
        (ok (equal '((1 :no)) answers))
        (testing "one after the frame is"
          (enter)
          (turn run)
          (ok (equal '((2 :no) (1 :no)) answers)))))))

(deftest what-comes-while-the-program-is-busy-keeps-its-order
  (let* ((queue nil) (log '())
         (program (program
                   (lambda (model)
                     (list (ui:window (list (ui:text-input "t" :key "x" :value (getf model :v)
                                                               :on-change '(:typed)))
                                      :key "main" :title "T" :on-close '(:closed))))
                   :init '(:v "")
                   :update (lambda (model message)
                             (push message log)
                             (when queue (funcall (shiftf queue nil)))
                             (if (eq (first message) :typed)
                                 (list :v (second message))
                                 model)))))
    (with-session (run backend program)
      (focus-on run "x")
      (cffi:with-foreign-strings ((a "a") (b "b") (c "c"))
        (flet ((enter-text (pointer)
                 (queue-event backend sdl:+sdl-event-text-input+
                              '(:struct sdl:sdl-text-input-event) :text pointer)))
          (setf queue (lambda ()
                        (enter-text b)
                        (queue-key backend sdl:+sdlk-backspace+)
                        (enter-text c)
                        (queue-window-event backend sdl:+sdl-event-window-close-requested+)))
          (enter-text a)
          (turn run)))
      (ok (equal '((:typed "a") (:typed "ab") (:typed "a") (:typed "ac") (:closed))
                 (reverse log))))))
