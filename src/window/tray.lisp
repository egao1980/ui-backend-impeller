(in-package #:ui-backend-impeller)

;;; The trays of the program as the system's, SDL's. The core says as data what there is; here a
;;; tray is made, changed in place, so that its icon does not blink, and destroyed.

(defparameter +icon-pixels+ 32 "The side of an icon that is drawn here.")

(defclass shown-tray ()
  ((native :initarg :native :reader tray-native :documentation "The CL-STACK-SDL3 tray.")
   (datum :initarg :datum :accessor tray-datum :documentation "What the core said of it last.")
   (given :initform '() :accessor tray-given
          :documentation "What its menu was made to say last, MENU-DATA.")
   (menu :initform '() :accessor tray-menu
         :documentation "The entries of its menu that say something, submenus too: (DATUM-PATH . ENTRY)
each. The path of the first one, which stands for the icon, is the tray's."))
  (:documentation "A tray of the program that shows."))

(defun impeller-trays (backend)
  "The CL-STACK-SDL3 trays BACKEND shows, a fresh list in the order of RENDERED-TRAYS. Empty when
VISIBLE was NIL and on a desktop with no tray."
  (let ((session (backend-session backend)))
    (and session (mapcar #'tray-native (session-trays session)))))

;;; ---- the icon ----

(defun square-icon (backend)
  "A filled square in the colour of the theme's primary buttons, as pixels: a tray needs an icon."
  (let* ((token (canvas:find-theme-token (core:rendered-backend-theme backend) :accent))
         (color (if (eq (core:rendered-backend-scheme backend) :dark)
                    (canvas:theme-token-dark token)
                    (canvas:theme-token-light token)))
         (pixels (make-array (* 4 +icon-pixels+ +icon-pixels+)
                             :element-type '(unsigned-byte 8) :initial-element 255)))
    (loop for at from 0 below (length pixels) by 4
          do (setf (aref pixels at) (canvas:theme-color-red color)
                   (aref pixels (+ at 1)) (canvas:theme-color-green color)
                   (aref pixels (+ at 2)) (canvas:theme-color-blue color)))
    (list pixels +icon-pixels+ +icon-pixels+)))

(defun drawn-icon (session source)
  "SOURCE, which only the renderer knows, as an image."
  (begin-drawing (session-graphics session) (window-target (first (session-windows session))))
  (picture-image (session-renderer session)
                 (canvas:make-draw-list
                  (canvas:draw-image source 0 0 +icon-pixels+ +icon-pixels+))
                 :scale 1 :width +icon-pixels+ :height +icon-pixels+))

(defun octets-image (image)
  "IMAGE with 8 bits a sample."
  (if (eql (image:image-depth image) 8)
      image
      (image:make-image :width (image:image-width image) :height (image:image-height image)
                        :format (image:image-format image) :depth 8
                        :pixels (image:depth-16-to-8 (image:image-pixels image)))))

(defun tray-icon (backend session name)
  "The icon NAME, an asset or NIL, as SDL takes it: (PIXELS WIDTH HEIGHT)."
  (let* ((images (backend-icons backend))
         (source (and name images (funcall images name))))
    (if source
        (let ((image (image:convert-image
                      (octets-image (if (typep source 'image:image)
                                        source
                                        (drawn-icon session source)))
                      :rgba)))
          (list (image:image-pixels image) (image:image-width image) (image:image-height image)))
        (square-icon backend))))

;;; ---- the menu ----

(defun menu-shape (datum)
  "What of DATUM cannot be changed in a menu that is there: kinds, key paths and their order."
  (labels ((shape (entry)
             (list (getf entry :kind) (getf entry :key-path)
                   (mapcar #'shape (getf entry :entries)))))
    (cons (getf datum :clickable) (mapcar #'shape (getf datum :entries)))))

(defun menu-data (session datum)
  "The entries of the menu for DATUM. SDL tells of no click on the icon, so a tray that hears one gets
a first entry for it, with a separator below. It says the tooltip, or without one the title of the
program's first window."
  (append (when (getf datum :clickable)
            (let ((tooltip (or (getf datum :tooltip) "")))
              (list (list :key-path (getf datum :key-path) :kind :button
                          :label (if (string= tooltip "") (first-title session) tooltip)
                          :enabled (getf datum :enabled))
                    (list :kind :separator))))
          (getf datum :entries)))

(defun first-title (session)
  "The title of the program's first window, while none shows of its oldest one, or an empty text."
  (let* ((run (session-run session)) (path (first (core:rendered-windows run)))
         (nodes (session-nodes session))
         (node (if path
                   (ui:ui-handle run path)
                   ;; handles are numbers that only grow
                   (loop for handle being the hash-keys of nodes minimize handle))))
    (or (cdr (assoc :title (gethash node nodes))) "")))

(defun choose-entry (session path)
  "The function of the entry at PATH, called inside SDL's poll, while the menu must stay as it is:
the turn tells the core. An event ends the wait for one, which a menu does not."
  (push path (session-chosen session))
  (sdl3:push-user-event))

(defun build-menu (session tray data)
  "The menu of TRAY anew."
  (let ((menu '()))
    (labels ((add (parent data)
               (dolist (datum data)
                 (destructuring-bind (&key key-path kind label enabled checked entries) datum
                   (if (eq kind :separator)
                       (sdl3:add-tray-entry parent nil :kind :separator)
                       (let ((entry (apply #'sdl3:add-tray-entry parent (or label "")
                                           :kind kind :enabled (and enabled t)
                                           (case kind
                                             (:submenu '())
                                             (t (list :checked (and checked t)
                                                      :function (lambda (entry)
                                                                  (declare (ignore entry))
                                                                  (choose-entry session key-path))))))))
                         (push (cons key-path entry) menu)
                         (add entry entries)))))))
      (mapc #'sdl3:remove-tray-entry (sdl3:tray-entries (tray-native tray)))
      (setf (tray-menu tray) '())
      (add (tray-native tray) data)
      (setf (tray-menu tray) (nreverse menu)
            (tray-given tray) data))))

(defun follow-menu (tray data)
  "Give the entries of TRAY's menu what DATA says and they do not have."
  (let ((entries (mapcar #'cdr (tray-menu tray))))
    (labels ((follow (data)
               (dolist (datum data)
                 (destructuring-bind (&key kind label enabled checked entries &allow-other-keys) datum
                   (unless (eq kind :separator)
                     (follow-entry (pop-entry) kind (or label "") (and enabled t) (and checked t))
                     (follow entries)))))
             (pop-entry () (pop entries))
             (follow-entry (entry kind label enabled checked)
               (unless (equal (sdl3:tray-entry-label entry) label)
                 (setf (sdl3:tray-entry-label entry) label))
               (unless (eq (sdl3:tray-entry-enabled-p entry) enabled)
                 (setf (sdl3:tray-entry-enabled-p entry) enabled))
               (when (and (eq kind :checkbox)
                          (not (eq (sdl3:tray-entry-checked-p entry) checked)))
                 (setf (sdl3:tray-entry-checked-p entry) checked))))
      (follow data))
    (setf (tray-given tray) data)))

;;; ---- the trays ----

(defun open-tray (backend session datum)
  "A tray for DATUM, with no menu yet, among SESSION's -> it, or NIL when the system refuses."
  (destructuring-bind (pixels width height) (tray-icon backend session (getf datum :icon))
    ;; only this call says whether there are trays
    (let ((native (handler-case
                      (sdl3:create-tray pixels width height :tooltip (getf datum :tooltip))
                    (sdl3:sdl3-call-error (cause)
                      (setf (session-no-tray-p session) t)
                      (ui:ui-backend-warn
                       (session-run session) 'core:host-trays-changed :cause cause
                       :message "This desktop shows no tray. The program goes on without it.")
                      nil))))
      (when native
        (let ((tray (make-instance 'shown-tray :native native :datum nil)))
          (setf (session-trays session) (append (session-trays session) (list tray)))
          tray)))))

(defun follow-tray (backend session tray datum)
  "Bring TRAY up to DATUM."
  (let ((before (tray-datum tray)) (native (tray-native tray)) (data (menu-data session datum)))
    (when before
      (unless (equal (getf before :tooltip) (getf datum :tooltip))
        (setf (sdl3:tray-tooltip native) (getf datum :tooltip)))
      (unless (equal (getf before :icon) (getf datum :icon))
        (apply #'sdl3:set-tray-icon native (tray-icon backend session (getf datum :icon)))))
    (if (and before (equal (menu-shape before) (menu-shape datum)))
        (follow-menu tray data)
        (build-menu session tray data))
    (setf (tray-datum tray) datum)))

(defun close-tray (session tray)
  (setf (session-trays session) (remove tray (session-trays session)))
  (sdl3:destroy-tray (tray-native tray)))

(defun close-trays (session)
  (call-each (mapcar (lambda (tray) (lambda () (close-tray session tray)))
                     (session-trays session))))

(defun follow-trays (backend session)
  "Show what the core says there is of trays."
  (let ((data (core:rendered-trays (session-run session))))
    (flet ((path (tray) (getf (tray-datum tray) :key-path)))
      (dolist (tray (session-trays session))
        (unless (find (path tray) data :key (lambda (datum) (getf datum :key-path)) :test #'equal)
          (close-tray session tray)))
      (dolist (datum data)
        (let ((tray (or (find (getf datum :key-path) (session-trays session)
                              :key #'path :test #'equal)
                        (and (not (session-no-tray-p session))
                             (open-tray backend session datum)))))
          (when tray (follow-tray backend session tray datum))))
      (setf (session-trays session)
            (sort (copy-list (session-trays session)) #'<
                  :key (lambda (tray)
                         (or (position (path tray) data :test #'equal
                                                        :key (lambda (datum) (getf datum :key-path)))
                             (length data))))))))

(defun follow-titles (session)
  "An entry that says the title of a window says the one there is now."
  (dolist (tray (session-trays session))
    (let ((data (menu-data session (tray-datum tray))))
      (unless (equal data (tray-given tray))
        (follow-menu tray data)))))

;;; ---- what a person chose ----

(defun give-chosen (session continue-p)
  "Tell the core what a person chose in the trays, oldest first, while CONTINUE-P answers true -> true
when there was something."
  (let ((paths (reverse (shiftf (session-chosen session) '()))))
    (dolist (path paths (and paths t))
      (when (funcall continue-p)
        (core:rendered-input (session-run session) (list :tray :key-path path))))))

(defun restore-checkboxes (session)
  "The system has turned the checkbox a person chose. It says what the program says again."
  (dolist (tray (session-trays session))
    (follow-menu tray (menu-data session (tray-datum tray)))))
