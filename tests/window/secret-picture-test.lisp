(in-package #:ui-backend-impeller/tests)

;;; The picture an agent gets of a secret container (ui-backend-impeller#6).

(deftest a-picture-hides-what-is-inside
  (flet ((pictures (label value secret)
           (with-session (run backend
                              (window-of (ui:stack (list (ui:button label :key "b")
                                                         (ui:text value :key "t"))
                                                   :key "box"
                                                   :a11y (when secret '(:secret t)))))
             (list (ui:ui-capture '("main") :run run)
                   ;; cut out where the capture has it, so its size tells nothing
                   (ui:ui-capture '("main" "box" "b") :run run)))))
    (let ((secret (pictures "hunter2" "abc" t)))
      (ok (every #'same-picture-p secret (pictures "a much longer name" "abcdefghijk" t)))
      (ok (notany #'same-picture-p secret (pictures "hunter2" "abc" nil))))))
