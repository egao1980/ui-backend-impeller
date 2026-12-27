(in-package #:ui-backend-impeller/tests)

;;; What a review of UI6 found where a window or an icon shows. Like ui6-tray-shown-test: on Windows
;;; on a private desktop, elsewhere where CL_STACK_UI_MAY_SHOW is 1.

(defmacro with-shown ((run backend program &rest options) &body body)
  "BODY in a session that shows its windows; skipped where nothing may show."
  `(if (may-show-p)
       (call-without-activation
        (lambda () (with-session (,run ,backend ,program :visible t ,@options) ,@body)))
       (skip "CL_STACK_UI_MAY_SHOW is not 1")))

(defmacro with-shown-trays ((run backend program &rest options) &body body)
  "WITH-SHOWN; skipped also where the system has no tray."
  `(with-shown (,run ,backend ,program ,@options)
     (if (window:impeller-trays ,backend)
         (progn ,@body)
         (skip "this desktop has no tray"))))

;;; ---- trays ----

(defun plain-tray-program ()
  "A window and a tray with :ON-CLICK, and with :MORE a second tray, whose icon is \"more\"."
  (program (lambda (model)
             (append (list (ui:window (list (ui:text "t")) :key "main" :title (getf model :title "T")
                                                           :visible (not (getf model :hidden))))
                     (unless (getf model :gone)
                       (list (apply #'ui:tray :key "tray" :icon "app" :on-click :tray
                                    (when (getf model :tip) (list :tooltip (getf model :tip))))))
                     (when (getf model :more)
                       (list (ui:tray :key "more" :icon "more" :tooltip "More" :on-click :more)))))))

(deftest the-entry-of-a-tray-without-a-tooltip
  (with-shown-trays (run backend (plain-tray-program) :images #'red-square)
    (flet ((label () (second (first (menu-data backend)))))
      (ok (equal (label) "T"))
      (send run '(:set :title "Other"))
      (ok (equal (label) "Other"))
      (send run '(:set :hidden t))
      (ok (equal (label) "Other") "also while no window shows")
      (send run '(:set :tip "Tip"))
      (ok (equal (label) "Tip"))
      (send run '(:set :title "Third"))
      (ok (equal (label) "Tip")))))

(deftest a-second-tray-that-is-refused
  (with-shown-trays (run backend (plain-tray-program) :images #'red-square)
    (flet ((tray-p () (and (getf (ui:backend-capabilities backend) :tray) t)))
      (let ((warnings 0))
        (with-function (sdl3:create-tray old)
            (lambda (&rest arguments)
              (declare (ignore arguments))
              (error 'sdl3:sdl3-call-error :function "SDL_CreateTray" :message "no"))
          (handler-bind ((warning (lambda (warning) (incf warnings) (muffle-warning warning))))
            (send run '(:set :more t))))
        (ok (= warnings 1)))
      (ok (tray-p) "one shows")
      (send run '(:set :tip "Tip"))
      (ok (equal (second (first (menu-data backend))) "Tip") "and follows the program")
      (send run '(:set :gone t))
      (ng (tray-p)))))

(deftest an-icon-that-fails-is-no-refused-tray
  (with-shown-trays (run backend (plain-tray-program)
                         :images (lambda (name)
                                   (if (equal name "more")
                                       (error 'sdl3:sdl3-call-error :function "SDL_Some" :message "no")
                                       (red-square name))))
    (let ((warnings 0))
      (ok (handler-bind ((warning (lambda (warning) (incf warnings) (muffle-warning warning))))
            (handler-case (progn (send run '(:set :more t)) nil)
              (error () t)))
          "the program is told")
      (ok (zerop warnings))
      (ok (getf (ui:backend-capabilities backend) :tray)))))

;;; ---- F6 ----

(deftest f6-to-a-minimised-window
  (with-shown (run backend (windows-program) :windows :all)
    (let ((two (window:impeller-window backend '("two"))))
      (flet ((minimised-p ()
               (logtest (sdl:sdl-get-window-flags two) sdl:+sdl-window-minimized+))
             (minimise ()
               (sdl3:with-sdl3-float-traps
                   (sdl:sdl-minimize-window two)
                 (sdl:sdl-sync-window two))
               (turn run)))
        (minimise)
        (cond ((not (minimised-p)) (skip "this desktop minimises no window"))
              ;; Wayland lets no program bring its own window back
              ((progn (sdl3:with-sdl3-float-traps
                          (sdl:sdl-restore-window two)
                        (sdl:sdl-sync-window two))
                 (turn run)
                 (minimised-p))
               (skip "this desktop restores no window"))
              (t (minimise)
                 (ok (minimised-p))
                 (queue-event backend sdl:+sdl-event-window-focus-gained+ '(:struct sdl:sdl-window-event)
                              :window-id (window-id backend "one"))
                 (queue-key backend sdl:+sdlk-f6+ :window-id (window-id backend "one"))
                 (turn run)
                 (sdl3:with-sdl3-float-traps (sdl:sdl-sync-window two))
                 (ng (minimised-p))))))))

;;; ---- a frame with nothing to be drawn on, which only Metal has ----

(deftest a-covered-window-waits
  (if (uiop:os-macosx-p)
      (with-shown (run backend (label-program))
        (queue-window-event backend sdl:+sdl-event-window-occluded+)
        (turn run)
        (let ((frames (frames backend)))
          (send run '(:set :label "two"))
          (queue-key backend sdl:+sdlk-f13+)
          (turn run 1/5)
          (ok (= (frames backend) frames))
          (ok (equal (picture-size (ui:ui-capture '("main") :run run)) (window-size backend))
              "a capture needs nothing to draw on")
          (queue-window-event backend sdl:+sdl-event-window-exposed+)
          (ok (wait-until (lambda () (turn run) (> (frames backend) frames)) 5))))
      (skip "only on macOS")))

(deftest a-window-behind-another
  ;; not SDL's events queued by hand: the system itself says that the window is covered
  (if (uiop:os-macosx-p)
      (with-shown (run backend (windows-program) :windows :all)
        (let ((one (window:impeller-window backend '("one")))
              (two (window:impeller-window backend '("two"))))
          (flet ((covered-p ()
                   (turn run)
                   (logtest (sdl:sdl-get-window-flags one) sdl:+sdl-window-occluded+))
                 (place (window x y width height)
                   (sdl3:with-sdl3-float-traps
                       (sdl:sdl-set-window-position window x y)
                     (sdl:sdl-set-window-size window width height)
                     (sdl:sdl-sync-window window)
                     (sdl:sdl-raise-window window)
                     (sdl:sdl-sync-window window))))
            (place one 200 200 200 150)
            (place two 100 100 500 400)
            (if (not (wait-until #'covered-p 10))
                (skip "the system does not say that the window is covered")
                (let ((frames (frames backend)))
                  (send run '(:set :one "new"))
                  (turn run 1/2)
                  (format t "~&covered: ~D frames~%" (- (frames backend) frames))
                  (setf frames (frames backend))
                  (place two 600 100 300 300)
                  (ok (wait-until (lambda () (not (covered-p))) 10) "it is seen again")
                  (ok (wait-until (lambda () (turn run) (> (frames backend) frames)) 5)
                      "and what changed behind the other is drawn"))))))
      (skip "only on macOS")))

(deftest nothing-to-draw-on-is-not-tried-at-every-event
  (if (uiop:os-macosx-p)
      (with-shown (run backend (label-program))
        (let ((tries 0) (frames (frames backend)) (start (get-internal-real-time)))
          (with-function (canvas:render-draw-list old)
              (lambda (&rest arguments)
                (declare (ignore arguments))
                (incf tries)
                (values nil nil))
            (ui:ui-send '(:set :label "two") run)
            (loop repeat 20
                  do (queue-key backend sdl:+sdlk-f13+)
                     (ui:backend-wait backend run 0))
            (ok (<= 1 tries
                    (+ 1 (ceiling (* 10 (- (get-internal-real-time) start))
                                  internal-time-units-per-second))))
            (ok (= (frames backend) frames)))
          (ok (wait-until (lambda () (turn run 1/5) (> (frames backend) frames)) 5)
              "and it is still owed")))
      (skip "only on macOS")))
