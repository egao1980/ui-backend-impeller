(in-package #:ui-backend-impeller/tests)

;;; What a UI Automation client in another process sees in the window and what it can do. The window
;;; is hidden, and both processes are on a private desktop (client-cases).

(defun every-kind-program ()
  (program
   (lambda (model)
     (flet ((of (key) (getf model key)))
       (ui:window
        (list (ui:button "Go" :key "go" :on-click :pressed)
              (ui:button "Off" :key "off" :on-click :never :enabled nil)
              (ui:checkbox "c" :key "sound" :label "Sound" :checked (of :sound)
                               :on-change '(:set :sound))
              (ui:text-input "n" :key "name" :label "Name" :value (of :name) :on-change '(:set :name))
              (ui:text-input "f" :key "fixed" :label "Fixed" :value "stays" :read-only t
                                 :on-change '(:set :fixed))
              (ui:slider "v" :key "volume" :label "Volume" :value (of :volume) :min 0 :max 10 :step 1
                             :on-change '(:set :volume))
              (ui:select-input "s" '(("r" . "Red") ("g" . "Green")) :key "color" :label "Color"
                                                                :value (of :color)
                                                                :on-change '(:set :color))
              (ui:details "More" (list (ui:button "Inside" :key "inside")) :key "more" :open (of :open)
                                                                          :on-toggle '(:set :open)))
        :key "main" :title "T")))
   :init (list :sound nil :name "Ada" :volume 3 :color "r" :open nil)))

(defun place-on-screen (run backend key-path)
  "Where the node is on the screen in pixels, x y width height: from the core's layout, the scale and
the window's own place."
  (on-ui (run)
    (destructuring-bind (x y width height) (core:rendered-rectangle run key-path)
      (destructuring-bind (left top) (client-origin backend)
        (let ((scale (core:rendered-backend-scale backend)))
          (list (+ left (* scale x)) (+ top (* scale y)) (* scale width) (* scale height)))))))

(defun same-place-p (one other)
  (and (= (length one) (length other) 4)
       (every (lambda (a b) (<= (abs (- a b)) 1)) one other)))

(deftest the-client-reads-the-window
  (with-client (run backend value (every-kind-program) :height 600)
    (ok (equal (shown-tree)
               '("Window" "T" ("Button" "Go") ("Button" "Off") ("CheckBox" "Sound") ("Edit" "Name")
                 ("Edit" "Fixed") ("Slider" "Volume") ("ComboBox" "Color") ("Group" "More"))))
    (loop for (kind name key patterns)
            in '(("Button" "Go" "go" ("Invoke")) ("CheckBox" "Sound" "sound" ("Toggle"))
                 ("Edit" "Name" "name" ("Text" "Value")) ("Slider" "Volume" "volume" ("RangeValue"))
                 ("ComboBox" "Color" "color" ("ExpandCollapse" "Selection" "Value"))
                 ("Group" "More" "more" ("ExpandCollapse")))
          do (testing name
               (ok (find-element "it" kind name))
               (ok (equal (ask "patterns" "it") patterns))
               (ok (eq (ask "get" "it" "IsEnabled") t))
               (ok (same-place-p (ask "get" "it" "BoundingRectangle")
                                 (place-on-screen run backend (list "main" key))))))
    (find-element "it" "Edit" "Name")
    (ok (equal (ask "get" "it" "Value") "Ada"))
    (find-element "it" "Slider" "Volume")
    (ok (equal (loop for property in '("RangeValue" "Minimum" "Maximum")
                     collect (ask "get" "it" property))
               '(3d0 0d0 10d0)))
    (find-element "it" "ComboBox" "Color")
    (ok (equal (ask "get" "it" "Value") "Red"))
    (find-element "it" "Button" "Off")
    (ok (null (ask "get" "it" "IsEnabled")))
    (ok (eql (told backend :requests) 0) "reading asks for nothing")))

(deftest the-places-follow-the-window
  (with-client (run backend value (every-kind-program) :height 600)
    (find-element "go" "Button" "Go")
    (find-element "name" "Edit" "Name")
    (flet ((right-p (variable key)
             (wait-until (lambda ()
                           (same-place-p (ask "get" variable "BoundingRectangle")
                                         (place-on-screen run backend (list "main" key))))
                         10)))
      (let ((before (ask "get" "go" "BoundingRectangle")))
        (on-ui (run) (sdl:sdl-set-window-position (window:impeller-window backend) 40 60))
        (settle run)
        (ok (right-p "go" "go") "moved")
        (ng (equal (ask "get" "go" "BoundingRectangle") before)))
      (let ((before (ask "get" "name" "BoundingRectangle")))
        (on-ui (run) (resize-window backend 700 600))
        (settle run)
        (ok (right-p "name" "name") "another size")
        (ng (equal (ask "get" "name" "BoundingRectangle") before))))))

(deftest the-client-acts
  (let ((program (every-kind-program))
        (name (format nil "Gr~Cce" (code-char #xE4))))
    (with-client (run backend value program :height 600)
      (flet ((last-message () (first (last (program-log program)))))
        (testing "a button is pressed, once"
          (find-element "it" "Button" "Go")
          (ok (eq (act run "invoke" "it") t))
          (ok (equal (program-log program) '(:pressed))))
        (testing "a text is set"
          (find-element "it" "Edit" "Name")
          (act run "set-value" "it" name)
          (ok (equal (last-message) (list :set :name name)))
          (ok (equal (ask "get" "it" "Value") name)))
        (testing "a check box is toggled"
          (find-element "it" "CheckBox" "Sound")
          (ok (eql (ask "get" "it" "ToggleState") 0))
          (act run "toggle" "it")
          (ok (equal (last-message) '(:set :sound t)))
          (ok (eql (ask "get" "it" "ToggleState") 1)))
        (testing "a slider gets a number"
          (find-element "it" "Slider" "Volume")
          (act run "set-number" "it" "7")
          (ok (and (equal (subseq (last-message) 0 2) '(:set :volume)) (= (third (last-message)) 7)))
          (ok (eql (ask "get" "it" "RangeValue") 7d0)))
        (testing "a list is opened and an option chosen"
          (find-element "it" "ComboBox" "Color")
          (act run "expand" "it")
          (ok (eql (ask "get" "it" "ExpandCollapseState") 1))
          (ok (find-element "green" "ListItem" "Green"))
          (act run "select" "green")
          (ok (equal (last-message) '(:set :color "g")))
          (ok (equal (ask "get" "it" "Value") "Green"))
          (act run "expand" "it")
          (act run "collapse" "it")
          (ok (eql (ask "get" "it" "ExpandCollapseState") 0))
          (ng (find-element "green" "ListItem" "Green")))
        (testing "details are opened and closed"
          (find-element "it" "Group" "More")
          (act run "expand" "it")
          (ok (equal (last-message) '(:set :open t)))
          (ok (find-element "inside" "Button" "Inside"))
          (act run "collapse" "it")
          (ok (equal (last-message) '(:set :open nil)))
          (ng (find-element "inside" "Button" "Inside"))))
      (ok (null (told backend :error)))
      (ok (eql (told backend :refused) 0))
      (ok (eql (told backend :dropped) 0)))))

(deftest what-the-client-may-not-do
  (let ((program (every-kind-program)))
    (with-client (run backend value program :height 600)
      (find-element "off" "Button" "Off")
      (find-element "fixed" "Edit" "Fixed")
      (ok (eq (first (act run "invoke" "off")) :error) "disabled")
      (ok (eq (ask "get" "fixed" "ValueIsReadOnly") t))
      (ok (eq (first (act run "set-value" "fixed" "new")) :error) "read only")
      (ok (equal (ask "get" "fixed" "Value") "stays"))
      (testing "numbers that are none are refused, without an error"
        (find-element "volume" "Slider" "Volume")
        (act run "set-number" "volume" "NaN")
        (act run "set-number" "volume" "Infinity")
        (act run "set-number" "volume" "-Infinity")
        (ok (eql (told backend :refused) 3))
        (ok (null (told backend :error)))
        (ok (eql (ask "get" "volume" "RangeValue") 3d0)))
      (ok (null (program-log program))))))

(deftest the-core-refuses-and-it-is-counted
  ;; pressed while the button was enabled, in the very batch that disables it
  (let* ((viewing (bt:make-semaphore)) (gate (bt:make-semaphore)) (stopped nil)
         (program (program (lambda (model)
                             (when (and (getf model :off) (not stopped))
                               (setf stopped t)
                               (bt:signal-semaphore viewing)
                               (bt:wait-on-semaphore gate))
                             (ui:window (list (ui:button "Go" :key "go" :on-click :pressed
                                                              :enabled (not (getf model :off))))
                                        :key "main" :title "T")))))
    (with-client (run backend value program)
      (find-element "go" "Button" "Go")
      (ui:ui-send '(:set :off t) run)
      (bt:wait-on-semaphore viewing)
      (unwind-protect (ok (eq (ask "invoke" "go") t))
        (bt:signal-semaphore gate))
      (settle run)
      (ok (equal (program-log program) '((:set :off t))))
      (ok (eql (told backend :requests) 0))
      (ok (eql (told backend :refused) 1))
      (ok (null (told backend :error)) "a refusal is no error"))))

(deftest something-out-of-view-comes-into-view
  (let ((program (program (lambda (model)
                            (declare (ignore model))
                            (ui:window (list (ui:scroll
                                              (loop for i below 40
                                                    collect (ui:button (format nil "Row ~D" i)
                                                                       :key (format nil "r~D" i)))
                                              :key "rows" :label "Rows"))
                                       :key "main" :title "T")))))
    (with-client (run backend value program)
      (let* ((rows (cddr (find "Rows" (cddr (shown-tree)) :key #'second :test #'equal)))
             (name (second (first (last rows))))
             (path (list "main" "rows" (format nil "r~A" (subseq name 4)))))
        (flet ((in-view-p ()
                 (on-ui (run) (equal (core:rendered-visible-rectangle run path)
                                     (core:rendered-rectangle run path)))))
          (ng (in-view-p) "the client is told of the first row below too")
          (find-element "row" "Button" name)
          (ok (eq (act run "into-view" "row") t))
          (ok (in-view-p))
          (ok (same-place-p (ask "get" "row" "BoundingRectangle")
                            (place-on-screen run backend path))))))))

;;; ---- text ----

(defparameter *grin* (string (code-char #x1F600)))

(defparameter *lines* (format nil "one~%two ~A x~%three~%four~%five~%six~%seven" *grin*))

(defparameter *break* (code-char #x2028) "What the client writes for a line break.")

(deftest the-client-reads-and-selects-text
  (with-client (run backend value
                (program (lambda (model)
                           (ui:window (list (ui:textarea "a" :key "area" :label "Lines" :rows 3
                                                             :value (getf model :area)
                                                             :on-change '(:set :area)))
                                      :key "main" :title "T"))
                         :init (list :area *lines*)))
    (find-element "area" "Edit" "Lines")
    (flet ((line () (remove *break* (ask "unit-at-caret" "area" "3"))))
      (ok (equal (ask "text" "area") (substitute *break* #\Newline *lines*)))
      (testing "a selection of the client is the field's"
        (ok (equal (act run "select-text" "area" "4" "7") "two"))
        (ok (equal (ask "selected-text" "area") '("two")))
        (ok (equal (on-ui (run) (core:rendered-text-selection run '("main" "area"))) '(4 . 7)))
        (ok (equal (line) (format nil "two ~A x" *grin*)) "the line at the caret"))
      (testing "an emoji is one character"
        (ok (equal (act run "select-text" "area" "8" "9") *grin*))
        (ok (equal (ask "selected-text" "area") (list *grin*))))
      (testing "what the person does is seen"
        (on-ui (run) (ui:ui-act '("main" "area") :focus :run run))
        (settle run)
        (on-ui (run) (chord run "Ctrl+Home"))
        (settle run)
        (ok (client-sees '("") "selected-text" "area"))
        (ok (equal (line) "one")))
      (testing "a place in the text comes into view"
        (ok (eq (act run "text-into-view" "area" "30") t))
        (ok (plusp (second (on-ui (run) (core:rendered-scroll run '("main" "area"))))))))
    (ok (null (told backend :error)))))

;;; ---- the focus ----

(deftest the-client-sees-where-the-focus-is
  ;; the messages are those Windows sends; the desktop's focus does not move
  (with-client (run backend value (every-kind-program) :height 600)
    (find-element "go" "Button" "Go")
    (find-element "name" "Edit" "Name")
    (flet ((focused () (list (ask "get" "go" "HasKeyboardFocus") (ask "get" "name" "HasKeyboardFocus"))))
      (on-ui (run) (ui:ui-act '("main" "go") :focus :run run))
      (settle run)
      (ok (equal (focused) '(nil nil)) "a window that is not in front has no focus for the client")
      (on-ui (run) (focus-window backend))
      (ok (equal (focused) '(t nil)))
      (on-ui (run) (ui:ui-act '("main" "name") :focus :run run))
      (settle run)
      (ok (equal (focused) '(nil t)) "moved by the program")
      (on-ui (run) (unfocus-window backend))
      (ok (equal (focused) '(nil nil)))
      (ok (equal (on-ui (run) (core:rendered-focus run)) '("main" "name"))
          "the node keeps the focus of the window"))))

;;; ---- a secret ----

(defun mentions-p (texts secret)
  (some (lambda (text) (search secret text)) texts))

(deftest a-password-is-nowhere-in-what-the-client-reads
  (let ((program (program (lambda (model)
                            (ui:window (list (ui:text-input "p" :key "pw" :label "Password"
                                                                :value (getf model :pw)
                                                                :a11y '(:secret t)
                                                                :on-change '(:set :pw))
                                             (ui:button "Go" :key "go"))
                                       :key "main" :title "T"))
                          :init '(:pw "hunter2"))))
    (with-client (run backend value program)
      (ok (find-element "pw" "Edit" "Password"))
      (ok (eq (ask "get" "pw" "IsPassword") t))
      (ok (equal (ask "get" "pw" "Value") ""))
      (ok (equal (ask "patterns" "pw") '("Value")) "no text pattern")
      (let ((texts (ask "texts" "root"))
            (alone (ask "texts" "pw")))
        (ok (mentions-p texts "Password") "the search finds what is there")
        (ng (mentions-p texts "hunter"))
        (testing "setting it works"
          (ok (eq (act run "set-value" "pw" "geheimnis") t))
          (ok (equal (program-log program) '((:set :pw "geheimnis"))))
          (ok (equal (ask "get" "pw" "Value") ""))
          (ng (mentions-p (ask "texts" "root") "geheim"))
          (ok (equal (ask "texts" "pw") alone) "nothing tells one text from another")))
      (ng (search "geheim" (prin1-to-string (window:impeller-accessibility-statistics backend)))))))
