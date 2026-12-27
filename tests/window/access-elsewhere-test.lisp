(in-package #:ui-backend-impeller/tests)

;;; Where cl-stack-accesskit has no library; anywhere but Windows on x86-64, which always has one.

(defun accesskit-here-p ()
  "True when cl-stack-accesskit has loaded a library, whatever the platform is."
  #+(or os-macosx linux) (and (cl-stack-accesskit:accesskit-library-path) t)
  #-(or os-macosx linux) nil)

(deftest the-window-opens-without-accessibility
  (if (accesskit-here-p)
      (skip "AccessKit has a library here")
      (with-session (run backend (label-program))
        (send run '(:set :label "two"))
        (let ((said (window:impeller-accessibility-statistics backend)))
          (ok (eq (getf said :state) :unsupported))
          (ok (null (getf said :error))))
        (ok (eql (getf (window:impeller-backend-resources backend) :adapters) 0))
        (ok (eql (getf (core:rendered-counts run) :accessibility) 0)))))
