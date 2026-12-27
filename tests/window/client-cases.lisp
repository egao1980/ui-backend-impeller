(in-package #:ui-backend-impeller/tests)

;;; The first file of ui-backend-impeller/client-tests: the cases that use the UI Automation client.
;;; That system is loaded in a Lisp on a private desktop, which
;;; the-cases-with-a-client-pass-on-a-private-desktop (access-desktop-test) starts.

(defvar *cases-without-a-client* (suite-tests (find-suite '#:ui-backend-impeller/tests))
  "What was there before the files below were loaded.")

(defun client-cases ()
  (remove-if (lambda (name) (member name *cases-without-a-client*))
             (suite-tests (find-suite '#:ui-backend-impeller/tests))))

(defun run-client-cases (&optional (names (client-cases)))
  "Run the cases NAMES: ((NAME STATE)...), a string and :PASSED, :FAILED, :SKIPPED or :NO-RESULT."
  (cl-stack-accesskit.desktop:require-private-desktop)
  (let ((results (nth-value 1 (run-tests names))))
    (loop for name in names
          for result = (find name results :key #'test-name)
          collect (list (string-downcase name)
                        (cond ((null result) :no-result)
                              ((typep result 'failed-test) :failed)
                              ((passed-tests result) :passed)
                              ((pending-tests result) :skipped)
                              (t :no-result))))))
