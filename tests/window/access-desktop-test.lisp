(in-package #:ui-backend-impeller/tests)

;;; The cases with a UI Automation client (ui-backend-impeller/client-tests), run on a private
;;; desktop. No client is used from this process.

(deftest a-client-is-refused-on-this-desktop
  (ok (eq :not-private
          (handler-case (progn (start-uia-client) nil)
            (cl-stack-accesskit.desktop:private-desktop-error (condition)
              (cl-stack-accesskit.desktop:private-desktop-error-reason condition))))))

(defun client-verdict (cases)
  "One assertion for each of CASES that did not pass, and one that says how many ran."
  (flet ((having (state) (remove state cases :key #'second :test-not #'eq)))
    (loop for (name state) in cases
          unless (member state '(:passed :skipped))
            do (fail (format nil "~A: ~(~A~)" name state)))
    (let ((count (format nil "~D cases with a client ran on a private desktop: ~D passed, ~D skipped; ~
                              no window of theirs came to the front"
                         (length cases) (length (having :passed)) (length (having :skipped)))))
      (format t "~&~A~%" count)
      (ok (having :passed) count))))

(deftest the-cases-with-a-client-pass-on-a-private-desktop
  (client-verdict (cl-stack-accesskit.desktop:private-desktop-value
                   "(run-client-cases)"
                   :systems '("ui-backend-impeller/client-tests")
                   :package '#:ui-backend-impeller/tests)))
