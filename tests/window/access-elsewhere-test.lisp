(in-package #:ui-backend-impeller/tests)

;;; Where there is no AccessKit adapter yet: anywhere but Windows on x86-64.

(deftest the-window-opens-without-accessibility
  (with-session (run backend (label-program))
    (send run '(:set :label "two"))
    (let ((said (window:impeller-accessibility-statistics backend)))
      (ok (eq (getf said :state) :unsupported))
      (ok (null (getf said :error))))
    (ok (eql (getf (window:impeller-backend-resources backend) :adapters) 0))
    (ok (eql (getf (core:rendered-counts run) :accessibility) 0))))
