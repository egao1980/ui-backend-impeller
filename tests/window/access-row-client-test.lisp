(in-package #:ui-backend-impeller/tests)

;;; Found by the review with a client.

(deftest the-client-chooses-a-row
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:table '(("Ada" 36) ("Bob" 40))
                                                       (list (canvas-protocol:column "Name" #'first :name "n")
                                                             (canvas-protocol:column "Age" #'second :name "a"))
                                                       :key "people" :caption "People" :selection-mode :single
                                                       :selected (getf model :chosen) :on-select '(:set :chosen)))
                                       :key "main" :title "T"))
                          :init (list :chosen '(1)))))
    (with-client (run backend value program :height 400)
      (ok (find-element "ada" "DataItem" "Ada, 36"))
      (ok (find-element "bob" "DataItem" "Bob, 40"))
      (ok (equal (list (ask "get" "ada" "ToggleState") (ask "get" "bob" "ToggleState")) '(0 1))
          "it is told which is chosen")
      (ok (eq (act run "toggle" "ada") t))
      (ok (client-sees 1 "get" "ada" "ToggleState"))
      (ok (client-sees 0 "get" "bob" "ToggleState"))
      (ok (eql (length (program-log program)) 1) "the program heard of it once")
      (ok (eql (told backend :refused) 0)))))
