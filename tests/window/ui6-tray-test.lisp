(in-package #:ui-backend-impeller/tests)

;;; The tray of a backend that shows nothing: it is not made, and everything else works. The
;;; native one is in ui6-tray-shown-test.

(defun red-square (name)
  "IMAGES for a tray: 32 by 32 red pixels for \"app\", or NIL."
  (when (equal name "app")
    (let ((pixels (make-array (* 32 32 4) :element-type '(unsigned-byte 8) :initial-element 255)))
      (loop for at from 0 below (length pixels) by 4
            do (setf (aref pixels (+ at 1)) 0 (aref pixels (+ at 2)) 0))
      (image:make-image :width 32 :height 32 :pixels pixels))))

(defun tray-program ()
  (program
   (lambda (model)
     (list* (ui:window (list (ui:text "t")) :key "main" :title "T")
            (unless (getf model :gone)
              (list (ui:tray
                     :key "tray" :icon (getf model :icon "app") :tooltip (getf model :tip "Tip")
                     :on-click :tray
                     :menu (ui:menu "M"
                                    (list (ui:menu-item (getf model :label "Open") :key "o"
                                                                                   :on-click :open)
                                          (ui:menu-separator :key "s")
                                          (ui:menu-item "Mute" :key "c" :kind :check
                                                               :checked (getf model :mute)
                                                               :on-click :mute)
                                          (ui:menu "More"
                                                   (list (ui:menu-item "Off" :key "x" :enabled nil))
                                                   :key "sub"))
                                    :key "m"))))))))

(deftest a-tray-of-a-hidden-backend
  (let ((program (tray-program)))
    (with-session (run backend program :images #'red-square)
      (ok (ui:backend-supports-p backend 'ui:tray))
      (ok (eql (getf (window:impeller-backend-resources backend) :trays) 0)
          "a backend that shows no window shows no icon")
      (ok (null (window:impeller-trays backend)))
      (ok (= 1 (length (core:rendered-trays run))) "the data are there")
      (core:rendered-input run '(:tray :key-path ("tray" "m" "o")))
      (turn run)
      (ok (equal (program-log program) '(:open))))))
