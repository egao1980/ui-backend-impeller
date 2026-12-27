(in-package #:ui-backend-impeller/tests)

;;; The words of the core against those of cl-stack-accesskit, and the two translations. No window
;;; and no client.

(defun core-words (name) (getf (core:rendered-accessibility-words) name))

(defun same-set-p (one other)
  (and (null (set-exclusive-or one other :test #'equal)) t))

(defun words-not-in (words known) (remove-if (lambda (word) (member word known)) words))

;;; ---- a new word on either side fails here ----

(deftest the-core-says-only-roles-there-are
  (let ((known (cl-stack-accesskit:accesskit-roles)))
    (dolist (table '(:roles :classes :parts))
      (ok (equal (words-not-in (mapcar (lambda (row) (first (last row))) (core-words table)) known) '())
          (format nil "~(~A~)" table)))
    ;; not in a table: a group with no name and a text field that is secret
    (ok (equal (words-not-in '(:generic-container :password-input :text-run) known) '()))
    (ok (eql (length known) 182) "AccessKit has no new role to look at")))

(deftest the-core-asks-for-actions-there-are
  (ok (same-set-p (cl-stack-accesskit:accesskit-actions)
                  (append (mapcar #'first (core-words :actions))
                          ;; those the core has nothing for
                          '(:blur :custom-action :hide-tooltip :show-tooltip :scroll-to-point
                            :set-sequential-focus-navigation-starting-point)))))

(deftest the-properties-have-the-types-of-the-layer
  (let ((types (cl-stack-accesskit:accesskit-properties)))
    (loop for (name type) in (core-words :properties)
          for theirs = (cdr (assoc name types))
          do (ok (cond ((and (consp type) (eq (first type) 'member))
                        ;; each word the core may say is one of the layer's
                        (and (consp theirs) (null (words-not-in (rest type) (rest theirs)))))
                       (t (eq theirs
                              (case name
                                (:bounds :rect)
                                (:actions :actions)
                                (:text-selection :selection)
                                ((:character-lengths :word-starts) :octets)
                                ((:character-positions :character-widths) :floats)
                                (t (cond ((equal type '(eql t)) :flag)
                                         ((equal type '(integer 1)) :id)
                                         (t (ecase type
                                              (string :string) (boolean :boolean)
                                              (real :double) (unsigned-byte :index)))))))))
                 (format nil "~(~A~)" name)))))

(deftest the-properties-the-core-does-not-say
  (ok (same-set-p
       (words-not-in (mapcar #'car (cl-stack-accesskit:accesskit-properties))
                     (mapcar #'first (core-words :properties)))
       '(:access-key :aria-current :author-id :auto-complete :background-color :braille-label
         :braille-role-description :child-actions :children :class-name :color-value
         :column-index-text :column-span :controls :custom-actions :described-by :details
         :error-message :flow-to :font-family :font-size :font-weight :foreground-color :hidden
         :html-id :html-tag :in-page-link-target :inner-html :is-grammar-error
         :is-line-breaking-object :is-page-breaking-object :is-search-match :is-spelling-error
         :is-suggestion :italic :labelled-by :language :list-style :live-atomic :member-of
         :numeric-value-jump :overline :owns :popup-for :radio-group :role-description
         :row-index-text :row-span :state-description :strikethrough :text-align
         :touch-transparent :transform :underline :vertical-offset :visited))))

(deftest the-reasons-of-the-core
  (ok (equal (core-words :refusals) '(:gone :disabled :read-only :unsupported :not-now))))

;;; ---- the core's answer for the layer ----

(defun answer (root focus &rest nodes)
  (list :token '(:any) :root root :focus focus :nodes nodes))

(defun data-node (data id)
  (find id (getf data :nodes) :key (lambda (node) (getf node :id))))

(deftest-parametrize a-property-is-translated
    ((name given expected) :ids ("bounds" "bounds-in-parts" "a-place-left-of-the-window"
                                 "active-descendant" "the-root-as-a-reference" "next-on-line"
                                 "previous-on-line" "text-selection" "a-false-boolean" "a-number"
                                 "actions")
     (:bounds '(10 20 30 40) '(10 20 40 60))
     (:bounds '(1/2 1/4 3 4) '(1/2 1/4 7/2 17/4))
     (:bounds '(-30 -40 10 20) '(-30 -40 -20 -20))
     (:active-descendant 9 9)
     (:active-descendant 7 0)
     (:next-on-line 9 9)
     (:previous-on-line 9 9)
     (:text-selection '((8 . 1) (9 . 4)) '(8 1 9 4))
     (:expanded nil nil)
     (:numeric-value 5/2 5/2)
     (:actions '(:click :focus) '(:click :focus)))
  (let ((node (data-node (window:impeller-accessibility-data
                          (answer 7 8 (list 7 :window '() '(8)) (list 8 :button (list name given) '())))
                         8)))
    (ok (eq (getf node :role) :button))
    (ok (equal (getf node name :absent) expected))))

(deftest a-tree-and-an-update
  (let ((given (answer 7 8 '(7 :window (:label "T") (8 9)) '(8 :button (:label "Go") ())
                       '(9 :label (:value "x") ()))))
    (let ((tree (window:impeller-accessibility-data given)))
      (ok (eql (getf tree :root) 0) "the root is 0 whatever window it is")
      (ok (eql (getf tree :focus) 8))
      (ok (equal (mapcar (lambda (node) (getf node :id)) (getf tree :nodes)) '(0 8 9)))
      (ok (equal (getf (data-node tree 0) :children) '(8 9)))
      (ok (stringp (cl-stack-accesskit:accesskit-tree-debug tree)) "the layer takes it"))
    (let ((update (window:impeller-accessibility-data given :update t)))
      (ok (eq (getf update :root :absent) :absent) "an update has no root")
      (ok (eql (getf update :focus) 8)))
    (ok (eql (getf (window:impeller-accessibility-data (answer 7 7) :update t) :focus) 0)
        "the focus on the window")))

(deftest a-run-that-shows-no-window
  (let ((tree (window:impeller-accessibility-data (answer nil nil)))
        (update (window:impeller-accessibility-data (answer nil nil) :update t)))
    (ok (eql (getf tree :root) 0))
    (ok (stringp (cl-stack-accesskit:accesskit-tree-debug tree)))
    (dolist (data (list tree update))
      (ok (equal (getf data :nodes) '((:id 0 :role :window))) "an empty window")
      (ok (eql (getf data :focus) 0)))))

(deftest a-password-field-has-an-empty-value
  ;; without one UI Automation offers no way to set it. It says the same whatever is in the field
  (let ((node (data-node (window:impeller-accessibility-data
                          (answer 7 8 '(7 :window () (8))
                                  '(8 :password-input (:label "Password" :actions (:focus :set-value)) ())))
                         8)))
    (ok (equal (getf node :value) ""))))

(deftest a-number-the-layer-cannot-hold-is-left-out
  (let* ((data (window:impeller-accessibility-data
                (answer 7 8 '(7 :window () (8))
                        (list 8 :slider (list :label "Big" :numeric-value 3 :max-numeric-value (expt 10 400))
                              '()))))
         (node (data-node data 8)))
    (ok (eql (getf node :numeric-value) 3))
    (ok (eq (getf node :max-numeric-value :absent) :absent))
    (ok (stringp (cl-stack-accesskit:accesskit-tree-debug data)))))

(defun gallery-trees (name)
  "What the layer says of the tree of the gallery program NAME at the start and after each step of
its script, on the core alone."
  (let* ((backend (core:make-rendered-backend :width 640 :height 480 :scale 2 :scheme :light))
         (run (ui:make-ui-run (gallery:gallery-program name) backend :agent-access :act)))
    (flet ((said ()
             (loop repeat 100 while (plusp (ui:ui-run-step run)))
             (cl-stack-accesskit:accesskit-tree-debug
              (window:impeller-accessibility-data (core:rendered-accessibility-tree run)))))
      (call-with-placeholders
       (lambda ()
         (ui:ui-run-start run)
         (cons (said)
               (loop for step in (gallery:gallery-agent-script name)
                     while (ui:ui-run-live-p run)
                     do (script-step run step)
                     collect (said))))))))

(deftest the-layer-takes-every-gallery-program
  (dolist (name (gallery:gallery-names :all t))
    (let ((trees (gallery-trees name)))
      (ok (and trees (every #'stringp trees)) (format nil "~(~A~)" name)))))

;;; ---- a request of the layer for the core ----

(defparameter +infinity+ (cl-stack-accesskit:with-accesskit-float-traps
                           (/ 1d0 (- 1d0 (read-from-string "1d0")))))
(defparameter +no-number+ (cl-stack-accesskit:with-accesskit-float-traps
                            (- +infinity+ +infinity+)))

(deftest-parametrize a-request-is-translated
    ((given expected) :ids ("click" "focus" "the-root" "expand" "text" "an-empty-text" "number"
                            "selected-text" "selection" "scroll" "page" "offset" "into-view"
                            "into-view-with-a-hint")
     ('(:action :click :node 3) '(:action :click :target 3))
     ('(:action :focus :node 3) '(:action :focus :target 3))
     ('(:action :focus :node 0) '(:action :focus :target 7))
     ('(:action :expand :node 3) '(:action :expand :target 3))
     ('(:action :set-value :node 3 :value "Ada") '(:action :set-value :target 3 :data "Ada"))
     ('(:action :set-value :node 3 :value "") '(:action :set-value :target 3 :data ""))
     ('(:action :set-value :node 3 :numeric-value 7d0) '(:action :set-value :target 3 :data 7d0))
     ('(:action :replace-selected-text :node 3 :value "x")
      '(:action :replace-selected-text :target 3 :data "x"))
     ('(:action :set-text-selection :node 3 :set-text-selection (4 1 5 2))
      '(:action :set-text-selection :target 3 :data ((4 . 1) (5 . 2))))
     ('(:action :scroll-down :node 3 :scroll-unit :item) '(:action :scroll-down :target 3 :data :item))
     ('(:action :scroll-left :node 3 :scroll-unit :page) '(:action :scroll-left :target 3 :data :page))
     ('(:action :set-scroll-offset :node 3 :set-scroll-offset (0d0 40d0))
      '(:action :set-scroll-offset :target 3 :data (0d0 40d0)))
     ('(:action :scroll-into-view :node 3) '(:action :scroll-into-view :target 3))
     ('(:action :scroll-into-view :node 3 :scroll-hint :top-left)
      '(:action :scroll-into-view :target 3)))
  (ok (equal (window:impeller-accessibility-request given 7) expected)))

(deftest-parametrize a-request-the-core-has-nothing-for
    ((given root) :ids ("blur" "custom" "tooltip" "point" "infinite" "minus-infinite" "no-number"
                        "no-value" "no-text" "no-selection" "no-unit" "infinite-offset" "no-offset"
                        "no-window")
     ('(:action :blur :node 3) 7)
     ('(:action :custom-action :node 3 :custom-action 1) 7)
     ('(:action :show-tooltip :node 3) 7)
     ('(:action :scroll-to-point :node 3 :scroll-to-point (1d0 2d0)) 7)
     ((list :action :set-value :node 3 :numeric-value +infinity+) 7)
     ((list :action :set-value :node 3 :numeric-value (- +infinity+)) 7)
     ((list :action :set-value :node 3 :numeric-value +no-number+) 7)
     ('(:action :set-value :node 3) 7)
     ('(:action :replace-selected-text :node 3) 7)
     ('(:action :set-text-selection :node 3) 7)
     ('(:action :scroll-down :node 3) 7)
     ((list :action :set-scroll-offset :node 3 :set-scroll-offset (list 0d0 +infinity+)) 7)
     ('(:action :set-scroll-offset :node 3) 7)
     ('(:action :focus :node 0) nil))
  ;; with a sound request beside it: a function that never answers does not pass
  (ok (window:impeller-accessibility-request '(:action :click :node 3) 7))
  (ok (null (window:impeller-accessibility-request given root))))
