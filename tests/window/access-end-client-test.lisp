(in-package #:ui-backend-impeller/tests)

;;; The cases of access-end-test that use the client.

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
