(in-package #:ui-backend-impeller)

;;; What the core tells and takes of accessibility, in the words of cl-stack-accesskit. No window
;;; and no native call: this file loads on every platform.

(defun finite-p (number)
  "True when a double holds NUMBER. No infinity is, and nothing that is no number."
  (sdl3:with-sdl3-float-traps (<= (abs number) most-positive-double-float)))

(defun all-finite-p (value)
  "True when a double holds each number in VALUE, an atom or a tree of conses."
  (typecase value
    (real (finite-p value))
    (cons (and (all-finite-p (car value)) (all-finite-p (cdr value))))
    (t t)))

;;; ---- the tree ----

(defun client-id (id root)
  "What the client calls the node ID of the core. The core counts from 1 and gives each window node
an id of its own; a tree of the client keeps its root for life, so that one is 0."
  (if (eql id root) 0 id))

(defun client-value (property value root)
  "VALUE of PROPERTY as the client has it."
  (case property
    (:bounds (destructuring-bind (x y width height) value
               (list x y (+ x width) (+ y height))))
    ((:active-descendant :previous-on-line :next-on-line) (client-id value root))
    (:text-selection (loop for (run . index) in value
                           collect (client-id run root)
                           collect index))
    (t value)))

(defun client-node (node root)
  (destructuring-bind (id role properties children) node
    (append (list :id (client-id id root) :role role)
            (loop for (property given) on properties by #'cddr
                  for value = (client-value property given root)
                  if (and (eq role :row) (eq property :selected))
                    ;; AccessKit gives UI Automation nothing to choose a row with or to see that it
                    ;; is chosen, and takes away its press. A toggle does all three
                    append (list :toggled (if value :true :false))
                  else when (all-finite-p value)
                    append (list property value))
            ;; UI Automation has no way to set a field without a value, and a password manager needs
            ;; one. It is the same whatever is in the field
            (when (eq role :password-input) (list :value ""))
            (list :children (mapcar (lambda (child) (client-id child root)) children)))))

(defun impeller-accessibility-data (answer &key update)
  "ANSWER of UI-BACKEND-RENDERED:RENDERED-ACCESSIBILITY-TREE as a tree of cl-stack-accesskit, or
with UPDATE one of RENDERED-ACCESSIBILITY-UPDATE as an update. The root of ANSWER has the id 0, in
every tree; with no root the answer is one window with nothing in it. A password field has the
value \"\", whatever is in it. A number that no double holds is left out. Pure: no window, no
native call."
  (destructuring-bind (&key root focus nodes &allow-other-keys) answer
    (append (unless update (list :root 0))
            (if root
                (list :focus (client-id focus root)
                      :nodes (mapcar (lambda (node) (client-node node root)) nodes))
                (list :focus 0 :nodes (list (list :id 0 :role :window)))))))

;;; ---- a request ----

(defparameter +action-types+ (getf (core:rendered-accessibility-words) :actions)
  "(ACTION [TYPE]) for each action of the core: the type of its data, none when it takes none.")

(defun request-data (request)
  "The data of REQUEST in the core's form, or NIL. A request has one of these keys at most."
  (destructuring-bind (&key value numeric-value scroll-unit set-scroll-offset set-text-selection
                       &allow-other-keys)
      request
    (or value numeric-value scroll-unit set-scroll-offset
        (when set-text-selection
          (destructuring-bind (anchor anchor-index focus focus-index) set-text-selection
            (list (cons anchor anchor-index) (cons focus focus-index)))))))

(defun impeller-accessibility-request (request root)
  "REQUEST of cl-stack-accesskit as one UI-BACKEND-RENDERED:RENDERED-ACCESSIBILITY-ACT takes, or
NIL when the core has nothing for it. ROOT: the core's id of the root the client has, or NIL.
Pure."
  (destructuring-bind (&key action node &allow-other-keys) request
    (let ((known (assoc action +action-types+))
          (target (if (eql node 0) root node))
          (data (request-data request)))
      (when (and known target)
        (destructuring-bind (&optional type) (rest known)
          (cond ((null type) (list :action action :target target))
                ((and (typep data type) (all-finite-p data))
                 (list :action action :target target :data data))))))))
