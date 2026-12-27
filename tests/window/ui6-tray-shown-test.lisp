(in-package #:ui-backend-impeller/tests)

;;; The native tray. It shows an icon, so on Windows it runs on a private desktop only (this file
;;; is in ui-backend-impeller/client-tests there) and elsewhere where nobody looks.

(defun may-show-p ()
  "True where an icon and a window may show. On Windows a desktop that is not private is an error."
  #+(and os-windows x86-64) (progn (cl-stack-accesskit.desktop:require-private-desktop) t)
  #-(and os-windows x86-64) (equal (uiop:getenv "CL_STACK_UI_MAY_SHOW") "1"))

(defun call-with-shown-tray (function)
  "FUNCTION on a run, its backend and its program, with a window and a tray that show; skipped
where nothing may show and where the system has no tray."
  (if (may-show-p)
      (call-without-activation
       (lambda ()
         (let ((program (tray-program)))
           (with-session (run backend program :visible t :images #'red-square)
             (if (window:impeller-trays backend)
                 (funcall function run backend program)
                 (skip "this desktop has no tray"))))))
      (skip "CL_STACK_UI_MAY_SHOW is not 1")))

(defmacro with-shown-tray ((run backend program) &body body)
  `(call-with-shown-tray (lambda (,run ,backend ,program)
                           (declare (ignorable ,run ,backend ,program))
                           ,@body)))

(defun entry-data (entry)
  "An entry as SDL has it."
  (list (sdl3:tray-entry-kind entry) (sdl3:tray-entry-label entry)
        (sdl3:tray-entry-enabled-p entry) (sdl3:tray-entry-checked-p entry)
        (when (eq (sdl3:tray-entry-kind entry) :submenu)
          (mapcar #'entry-data (sdl3:tray-entries entry)))))

(defun menu-data (backend)
  (mapcar #'entry-data (sdl3:tray-entries (first (window:impeller-trays backend)))))

(defun entry-called (backend label)
  (find label (sdl3:tray-entries (first (window:impeller-trays backend)))
        :key #'sdl3:tray-entry-label :test #'equal))

(deftest a-native-tray
  (with-shown-tray (run backend program)
    (ok (getf (ui:backend-capabilities backend) :tray))
    (ok (eql (getf (window:impeller-backend-resources backend) :trays) 1))
    (ok (equal (sdl3:tray-tooltip (first (window:impeller-trays backend))) "Tip"))
    ;; SDL tells of no click on the icon: the first entry stands for it
    (ok (equal (menu-data backend)
               '((:button "Tip" t nil nil)
                 (:separator nil t nil nil)
                 (:button "Open" t nil nil)
                 (:separator nil t nil nil)
                 (:checkbox "Mute" t nil nil)
                 (:submenu "More" t nil ((:button "Off" nil nil nil))))))))

(deftest a-selection-in-a-native-tray
  (with-shown-tray (run backend program)
    (sdl3:click-tray-entry (entry-called backend "Tip"))
    (turn run)
    (sdl3:click-tray-entry (entry-called backend "Open"))
    (turn run)
    (sdl3:click-tray-entry (entry-called backend "Mute"))
    (turn run)
    (ok (equal (program-log program) '(:tray :open :mute)))
    (ok (not (sdl3:tray-entry-checked-p (entry-called backend "Mute")))
        "the system checked it and the program did not: it is as the program says")
    (send run '(:set :mute t))
    (ok (sdl3:tray-entry-checked-p (entry-called backend "Mute")))))

(deftest a-native-tray-changes
  (with-shown-tray (run backend program)
    (let ((tray (first (window:impeller-trays backend))))
      (send run '(:set :tip "New"))
      (send run '(:set :label "Show"))
      (send run '(:set :icon "none"))
      (ok (eq tray (first (window:impeller-trays backend))) "the icon does not blink")
      (ok (equal (sdl3:tray-tooltip tray) "New"))
      (ok (entry-called backend "Show"))
      (ok (not (entry-called backend "Open")))
      (send run '(:set :gone t))
      (ok (null (window:impeller-trays backend)))
      (ok (ui:ui-run-live-p run) "the last tray does not end the program")
      (send run '(:set :gone nil))
      (ok (= 1 (length (window:impeller-trays backend)))))
    (ui:ui-stop run)
    (ui:ui-run-step run)
    (ui:backend-stop backend)
    (ok (everything-gone-p backend))))
