(in-package #:ui-backend-impeller/tests)

;;; The end of a session. A wrong order ends the process, so the hard case has a process of its own.

(deftest stopping-twice
  (let ((backend (window:make-impeller-backend :visible nil :width 400 :height 300)))
    (let ((run (ui:make-ui-run (label-program) backend)))
      (ui:ui-run-start run)
      (ok (not (everything-gone-p backend)))
      (ui:backend-stop backend)
      (ok (everything-gone-p backend) "with a run that is still live")
      (ui:backend-stop backend)
      (ok (everything-gone-p backend)))))

(deftest one-backend-twice
  (let ((backend (window:make-impeller-backend :visible nil :scheme :light
                                               :width 400 :height 300)))
    (flet ((picture ()
             (let ((run (ui:make-ui-run (label-program) backend :agent-access :act)))
               (unwind-protect
                    (progn (ui:ui-run-start run)
                           (turn run)
                           (ui:ui-capture '("main") :run run))
                 (ui:backend-stop backend)))))
      (let ((first (picture)))
        (ok (everything-gone-p backend))
        (ok (same-picture-p first (picture)) "the second start is as good as the first")
        (ok (everything-gone-p backend))))))

(defun child-session ()
  "What the child process does: sessions that end right after a frame with a translucent layer.
A disabled button is one."
  (dotimes (i 5)
    (let* ((backend (window:make-impeller-backend :visible nil :width 400 :height 300))
           (run (ui:make-ui-run (window-of (ui:button "Go" :key "go" :enabled nil)) backend)))
      (ui:ui-run-start run)
      (turn run)
      (assert (find :layer (core:rendered-draw-list run) :key #'first))
      (assert (plusp (frames backend)))
      (ui:backend-stop backend)
      (assert (everything-gone-p backend))))
  (format t "~&the child is done~%")
  (finish-output))

(defun child-forms ()
  "The text of the forms that load this system in another image from where this one has it, and
run CHILD-SESSION."
  (format nil "(require :asdf)~@
               (asdf:initialize-source-registry~@
                '(:source-registry ~{(:directory ~S) ~}:ignore-inherited-configuration))~@
               (asdf:load-system \"ui-backend-impeller/tests\")~@
               (ui-backend-impeller/tests::child-session)~@
               (uiop:quit 0)~%"
          (remove-duplicates
           (loop for name in (asdf:already-loaded-systems)
                 for file = (asdf:system-source-file name)
                 when file
                   collect (uiop:native-namestring (uiop:pathname-directory-pathname file)))
           :test #'equal)))

#+sbcl
(defun run-child (forms &optional (seconds 600))
  "FORMS, a text, in a fresh SBCL -> its exit code, :HANGS after SECONDS, and what it wrote."
  (uiop:with-temporary-file (:pathname source :stream stream :external-format :utf-8)
    (write-string forms stream)
    :close-stream
    (uiop:with-temporary-file (:pathname log)
      (let* ((child (uiop:launch-program
                     (list (uiop:native-namestring sb-ext:*runtime-pathname*)
                           "--core" (uiop:native-namestring sb-ext:*core-pathname*)
                           "--noinform" "--no-sysinit" "--no-userinit" "--disable-debugger"
                           "--load" (uiop:native-namestring source))
                     :output log :error-output :output))
             (ended (wait-until (lambda () (not (uiop:process-alive-p child))) seconds)))
        (unless ended (uiop:terminate-process child :urgent t))
        (let ((code (uiop:wait-process child)))
          (values (if ended code :hangs)
                  (uiop:read-file-string log :external-format :utf-8)))))))

(deftest the-process-survives-a-translucent-layer
  #-sbcl (skip "the command line of a child is written for SBCL")
  #+sbcl
  (multiple-value-bind (code output) (run-child (child-forms))
    (ok (eql code 0) (format nil "the child ended with ~A: ~A" code
                             (let ((start (or (search "Unhandled" output) 0)))
                               (subseq output start (min (length output) (+ start 500))))))
    (ok (search "the child is done" output) "it came to its end")))
