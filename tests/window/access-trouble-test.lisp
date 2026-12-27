(in-package #:ui-backend-impeller/tests)

;;; Found by the review of the window: trouble that must not grow, and a request that was meant for
;;; another window.

(defun call-with-replaced (function name make)
  "FUNCTION while the exported function NAME is the one MAKE answers for it."
  (let ((old (fdefinition name)))
    (unwind-protect (progn (setf (fdefinition name) (funcall make old))
                           (funcall function))
      (setf (fdefinition name) old))))

(defun call-with-action-function (function)
  "FUNCTION on a function that asks for a request as an assistive client does: it gives it to the
adapter made last."
  (let ((action nil))
    (call-with-replaced
     (lambda () (funcall function (lambda (request) (funcall action request))))
     'cl-stack-accesskit:make-accesskit-adapter
     (lambda (old)
       (lambda (window &rest options)
         (setf action (getf options :action))
         (apply old window options))))))

(deftest the-warning-cannot-end-the-program
  (let ((stream (make-string-output-stream)))
    (close stream)
    (call-with-a-broken-text
     (lambda (broken)
       (with-session (run backend (broken-program broken :broken t))
         (let ((outcome (handler-case
                            (let ((*error-output* stream))
                              (ask-for-the-tree backend)
                              (send run '(:set :button "Stay"))
                              :went-on)
                          (error (condition) (type-of condition)))))
           (ok (eq outcome :went-on)))
         (ok (told backend :error) "it is kept")
         (ok (ui:ui-run-live-p run)))))))

(deftest-parametrize a-row-that-can-be-chosen-is-a-toggle
    ;; AccessKit gives UI Automation no way to choose a row, and takes its press away
    ((given expected) :ids ("chosen" "not-chosen" "no-selection")
     ('(:label "Ada, 36" :selected t) '(:true :absent))
     ('(:label "Ada, 36" :selected nil) '(:false :absent))
     ('(:label "Ada, 36") '(:absent :absent)))
  (let ((node (data-node (window:impeller-accessibility-data
                          (answer 7 8 '(7 :window () (8)) (list 8 :row given '())))
                         8)))
    (ok (equal (list (getf node :toggled :absent) (getf node :selected :absent)) expected))
    (ok (equal (getf node :label) "Ada, 36"))))

(defun two-windows (between)
  "A program that shows one long window or another; BETWEEN is called while it makes the second."
  (program (lambda (model)
             (let ((second-p (getf model :second)))
               (when second-p (funcall between))
               (ui:window (loop for line below 80
                                collect (ui:text (format nil "~:[First~;Second~] ~D" second-p line)
                                                 :key line))
                          :key (if second-p "second" "first") :title "T" :width 300 :height 200)))
           :init (list :second nil)))

(deftest-parametrize a-request-for-the-window-means-the-one-the-client-had
    ((changes-p done refused) :ids ("the-same-window" "another-one-meanwhile")
     (nil 1 0)
     (t 0 1))
  (call-with-action-function
   (lambda (ask)
     (flet ((scroll () (funcall ask '(:action :scroll-down :node 0 :scroll-unit :page))))
       (let ((asked nil))
         (with-session (run backend (two-windows (lambda ()
                                                   (unless (shiftf asked t) (scroll)))))
           (ask-for-the-tree backend)
           (if changes-p (ui:ui-send '(:set :second t) run) (scroll))
           ;; turns of the backend alone, so that it is asked inside of one
           (loop repeat 4 do (ui:backend-wait backend run 1/50))
           (turn run)
           (ok (eql (told backend :requests) done))
           (ok (eql (told backend :refused) refused))))))))

(deftest the-warning-says-what-was-lost
  (call-with-action-function
   (lambda (ask)
     (with-warnings-in (warnings)
       (with-session (run backend (label-program))
         (ask-for-the-tree backend)
         (call-with-replaced
          (lambda ()
            (funcall ask '(:action :scroll-down :node 0 :scroll-unit :page))
            (turn run))
          'core:rendered-accessibility-act
          (lambda (old)
            (declare (ignore old))
            (lambda (&rest arguments)
              (declare (ignore arguments))
              (error "it cannot be done"))))
         (ok (eql (told backend :refused) 1))
         (ok (eql (length warnings) 1))
         (ok (search "request" (first warnings)))
         (ng (search "tree" (first warnings)) "the client has its tree"))))))
