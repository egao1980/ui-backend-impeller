(in-package #:ui-backend-impeller/tests)

;;; For the tests of text input in the window: a program with a field, SDL's text events put into the
;;; test's own queue, and a run of the core on real paragraphs without any window. Nothing here needs
;;; the keyboard's focus or touches the input language.

(defparameter +field+ '("main" "x"))

(defun field-program (text &rest options)
  "A button, key \"b\", which has the focus first, and a text input, key \"x\", that stores what is typed
as the model's :V. OPTIONS are the field's."
  (program (lambda (model)
             (ui:window (list (ui:button "B" :key "b")
                              (apply #'ui:text-input "t" :key "x" :value (getf model :v)
                                                         :on-change '(:set :v) options))
                        :key "main" :title "T"))
           :init (list :v text)))

(defun field-text (run)
  "The value the native field has."
  (labels ((find-in (nodes)
             (loop for (nil key props children) in nodes
                   thereis (if (equal key "x") (cdr (assoc :value props)) (find-in children)))))
    (find-in (core:rendered-snapshot run))))

(defun focus-on (run key)
  (ui:ui-act (list "main" key) :focus :run run)
  (turn run))

(defun text-event (run backend text)
  "SDL's event of an entered TEXT, and what follows from it."
  (cffi:with-foreign-string (pointer text :encoding :utf-8)
    (queue-event backend sdl:+sdl-event-text-input+ '(:struct sdl:sdl-text-input-event)
                 :text pointer)
    (turn run)))

(defun editing-event (run backend text &optional (start -1) (length -1))
  "SDL's event of a composition: TEXT, the caret at START, a clause of LENGTH from there. -1 is SDL's
word for unknown."
  (cffi:with-foreign-string (pointer text :encoding :utf-8)
    (queue-event backend sdl:+sdl-event-text-editing+ '(:struct sdl:sdl-text-editing-event)
                 :text pointer :start start :length length)
    (turn run)))

(defun area-of (run backend)
  "What SDL has to be told for the caret of the field: its rectangle in SDL's coordinates, the place
rounded down, the size up and at least 1."
  (let ((k (/ (rational (core:rendered-backend-scale backend))
              (rational (sdl:sdl-get-window-pixel-density (window:impeller-window backend))))))
    (destructuring-bind (x y width height) (core:rendered-caret-rectangle run +field+)
      (list (floor (* k x)) (floor (* k y))
            (max 1 (ceiling (* k width))) (max 1 (ceiling (* k height))) 0))))

(defun told-area (backend)
  (multiple-value-list (sdl3:text-input-area (window:impeller-window backend))))

(defun listening-p (backend)
  (sdl3:text-input-active-p (window:impeller-window backend)))

;;; ---- real paragraphs, no window ----

(defun call-with-paragraphs (function node width)
  "FUNCTION on a run of the core alone, with NODE, key \"x\", in a window WIDTH wide and canvas-backend-
impeller's measurer. NODE has the focus and the caret before its text."
  (canvas-backend-impeller:with-impeller-measurer (measurer)
    (let ((run (ui:make-ui-run (window-of node)
                               (core:make-rendered-backend :measurer measurer :width width :height 400
                                                           :scheme :light)
                               :agent-access :act)))
      (ui:ui-run-start run)
      (ui:ui-run-step run)
      (ui:ui-act +field+ :focus :run run)
      (ui:ui-run-step run)
      (chord run "Ctrl+Home")
      (funcall function run))))

(defmacro with-paragraphs ((run node &optional (width 1000)) &body body)
  `(call-with-paragraphs (lambda (,run) ,@body) ,node ,width))

(defun chord (run &rest chords)
  (dolist (chord chords)
    (core:rendered-input run (list :key :chord chord))
    (ui:ui-run-step run)))

(defun place (run)
  "(INDEX X Y) of the caret."
  (destructuring-bind (x y width height) (core:rendered-caret-rectangle run +field+)
    (declare (ignore width height))
    (list (cdr (core:rendered-text-selection run +field+)) x y)))

(defun walk (run chord)
  "The places of the caret from here on, CHORD after CHORD, until it stands still."
  (loop with places = (list (place run))
        repeat 500
        do (chord run chord)
           (let ((place (place run)))
             (when (equal place (first places)) (return (reverse places)))
             (push place places))
        finally (error "The caret does not come to an end with ~A." chord)))

(defun code-text (&rest codes) (map 'string #'code-char codes))
