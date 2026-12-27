(in-package #:ui-backend-impeller/tests)

;;; ui-backend-impeller/bus-tests: what is true on Linux with AccessKit's library, with an
;;; accessibility bus and without one. AccessKit keeps its connection as long as the process, so one
;;; process runs one case, which CL_STACK_UI_ACCESS_BUS names: 1 or 0. Only on a hidden display and a
;;; private D-Bus session, never a person's: a case tells the bus that a client is there.

(defun say-a-client-is-there (there-p)
  "Tell the accessibility bus of this D-Bus session that an assistive client is there, or none."
  (uiop:run-program (list "dbus-send" "--session" "--print-reply" "--dest=org.a11y.Bus"
                          "/org/a11y/bus" "org.freedesktop.DBus.Properties.Set"
                          "string:org.a11y.Status" "string:IsEnabled"
                          (format nil "variant:boolean:~:[false~;true~]" there-p))
                    :output nil :error-output :output))

(defun access-state-p (run backend state)
  "True when the state of BACKEND's accessibility becomes STATE while RUN goes on."
  (wait-until (lambda ()
                (turn run)
                (eq (getf (window:impeller-accessibility-statistics backend) :state) state))))

(defun report-access (what backend)
  (format t "~&~A: ~S~%" what (window:impeller-accessibility-statistics backend)))

(deftest with-an-accessibility-bus
  (with-session (run backend (label-program))
    (report-access "with a bus, no client" backend)
    (ok (access-state-p run backend :waiting))
    (ok (eql (getf (window:impeller-backend-resources backend) :adapters) 1))
    (say-a-client-is-there t)
    (unwind-protect
         (progn
           (ok (access-state-p run backend :active) "the client is noticed")
           (send run '(:set :label "two"))
           (report-access "with a bus and a client" backend)
           (ok (plusp (getf (window:impeller-accessibility-statistics backend) :trees)))
           (ok (plusp (getf (window:impeller-accessibility-statistics backend) :updates))))
      (say-a-client-is-there nil))
    (ok (access-state-p run backend :waiting) "the client has gone")
    (ok (null (getf (window:impeller-accessibility-statistics backend) :error)))))

(deftest without-an-accessibility-bus
  (let ((warnings 0))
    (handler-bind ((warning (lambda (condition)
                              (incf warnings)
                              (muffle-warning condition))))
      (with-session (run backend (label-program))
        (let ((frames (frames backend)))
          (send run '(:set :label "two"))
          (turn run 1)
          (report-access "without a bus" backend)
          (ok (> (frames backend) frames) "the window draws"))
        (let ((said (window:impeller-accessibility-statistics backend)))
          (ok (eq (getf said :state) :waiting))
          (ok (null (getf said :error))))))
    (ok (zerop warnings))))

(defun run-bus-case ()
  "Run the case CL_STACK_UI_ACCESS_BUS names -> true when it passed."
  (let ((said (uiop:getenv "CL_STACK_UI_ACCESS_BUS")))
    (rove:run-test (cond ((equal said "1") 'with-an-accessibility-bus)
                         ((equal said "0") 'without-an-accessibility-bus)
                         (t (error "CL_STACK_UI_ACCESS_BUS is 1 or 0."))))))
