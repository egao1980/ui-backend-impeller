(in-package #:ui-backend-impeller)

;;; What there is: the backend with its options, the host the core asks, and the session, which
;;; holds everything that lives between a start and a stop. A native thing is alive exactly when
;;; its slot of the session is not NIL.

(defclass session ()
  ((run :initarg :run :reader session-run)
   (sdl-p :initform nil :accessor session-sdl-p
          :documentation "True when this session opened SDL and so has to close it.")
   (window :initform nil :accessor session-window)
   (window-id :initform nil :accessor session-window-id)
   (graphics :initform nil :accessor session-graphics :documentation "What draws.")
   (target :initform nil :accessor session-target :documentation "What it draws the window into.")
   (renderer :initform nil :accessor session-renderer :documentation "It owns the measurer.")
   (watch :initform nil :accessor session-watch :documentation "The token of the event watch.")
   (cursors :initform '() :accessor session-cursors :documentation "(SHAPE . POINTER) each.")
   ;; the window
   (nodes :initform (make-hash-table) :reader session-nodes
          :documentation "By handle, the props of each mounted window node, an alist.")
   (applied :initform '() :accessor session-applied
            :documentation "A plist of the props the window has.")
   (shown-p :initform nil :accessor session-shown-p)
   (own-pixels :initform nil :accessor session-own-pixels
               :documentation "The size, (WIDTH HEIGHT), this backend asked for last, or NIL when
a person gave the window another one since.")
   (pixels :initform nil :accessor session-pixels
           :documentation "The last size of the window, (WIDTH HEIGHT), that was not empty.")
   (retry-p :initform nil :accessor session-retry-p
            :documentation "True when there was nothing to draw on; the next turn tries again.")
   ;; frames
   (owed-p :initform nil :accessor session-owed-p)
   (drawn-pixels :initform nil :accessor session-drawn-pixels
                 :documentation "The size, (WIDTH HEIGHT), of the last frame.")
   (minimised-p :initform nil :accessor session-minimised-p)
   (failure :initform nil :accessor session-failure
            :documentation "The first error of a frame drawn where nothing can be signalled.")
   (work-start :initform 0 :accessor session-work-start
               :documentation "When the work that leads to the next frame began.")
   ;; the loop
   (stop-wanted-p :initform nil :accessor session-stop-wanted-p
                  :documentation "True when the stop was asked for inside SDL's event watch.")
   (wake-lock :initform (bt:make-lock :name "ui-backend-impeller wake") :reader session-wake-lock
              :documentation "Guards the two slots below.")
   (wake-under-way-p :initform nil :accessor session-wake-under-way-p)
   (accepting-p :initform t :accessor session-accepting-p
                :documentation "False from the moment the stop begins.")
   (bridge :initform (make-instance 'bridge) :reader session-bridge
           :documentation "To the assistive clients."))
  (:documentation "An open window and everything that belongs to it."))

(defclass impeller-host (core:rendered-host)
  ((backend :initform nil :accessor host-backend))
  (:documentation "SDL as the host of the core: the scale of the window, the system's appearance,
cursors and clipboard, and a measurer of the fonts Impeller draws with. With no window open it
answers what a plain UI-BACKEND-RENDERED:RENDERED-HOST does."))

(defgeneric impeller-backend-visible-p (backend)
  (:documentation "The VISIBLE that BACKEND was made with: false when its window stays hidden."))

(defclass impeller-backend (core:rendered-backend)
  ((visible-p :initarg :visible-p :reader impeller-backend-visible-p)
   (follow-system-p :initarg :follow-system-p :reader follow-system-p
                    :documentation "True with the scheme :SYSTEM.")
   (frame-hook :initarg :frame-hook :reader frame-hook)
   (made-width :initarg :made-width :reader made-width
               :documentation "What the maker gave as WIDTH; the core's own slot changes.")
   (made-height :initarg :made-height :reader made-height)
   (session :initform nil :accessor backend-session)
   (statistics :initform '(:frames 0 :wakes 0 :update (0 0) :draw (0 0) :swap (0 0))
               :accessor statistics
               :documentation "Never changed in place, so that any thread can read it.")
   (accessibility-lock :initform (bt:make-lock :name "ui-backend-impeller accessibility")
                       :reader accessibility-lock
                       :documentation "Guards the slot below and the requests that wait. Nothing is called under it.")
   (accessibility-record :initform (list :trees 0 :updates 0 :requests 0 :refused 0 :dropped 0
                                         :error nil)
                         :accessor accessibility-record))
  (:documentation "A backend in an SDL3 window drawn with Impeller. It is a
UI-BACKEND-RENDERED:RENDERED-BACKEND, and every function of that package works on its run. Make
one with MAKE-IMPELLER-BACKEND."))

(defun make-impeller-backend (&key (visible t) width height theme (scheme :system) images rules
                                frame-hook)
  "An IMPELLER-BACKEND. Nothing is opened before a run starts on it. VISIBLE: a boolean; NIL
keeps the window hidden for good, and everything else works as with a shown one, frames too.
WIDTH and HEIGHT: the window in units, NIL for the shown window's own or its content's. THEME: a
CANVAS:THEME. SCHEME: :SYSTEM, which follows the system, :LIGHT or :DARK. IMAGES: a function from
an asset name to a source CANVAS:DRAW-IMAGE takes, or NIL. RULES: by default
UI-BACKEND-RENDERED:RENDERED-RULES. FRAME-HOOK: a function of the run that is called on the UI
thread after each frame, or NIL; it may call UI:UI-CAPTURE. A wrong value is a TYPE-ERROR."
  (check-type visible boolean)
  (check-type scheme (member :system :light :dark))
  (check-type frame-hook (or null function))
  (let* ((host (make-instance 'impeller-host))
         (backend (make-instance 'impeller-backend
                                 :visible-p visible :frame-hook frame-hook
                                 :follow-system-p (eq scheme :system)
                                 :made-width width :made-height height
                                 :host host :width width :height height :theme theme
                                 ;; NIL: the core asks the host at each start
                                 :scheme (unless (eq scheme :system) scheme)
                                 :images images :rules rules)))
    (setf (host-backend host) backend)
    backend))

(defun impeller-window (backend)
  "The SDL_Window pointer of BACKEND, or NIL when none is open."
  (let ((session (backend-session backend)))
    (and session (session-window session))))

(defun impeller-backend-resources (backend)
  "How many native things of BACKEND are alive, a fresh plist: :WINDOWS, :TARGETS (what frames are
drawn into: a framebuffer or a Metal layer), :GL-CONTEXTS (none with Metal), :CONTEXTS
(Impeller's), :RENDERERS, :MEASURERS, :CURSORS and :ADAPTERS (for assistive clients). All are 0
before a start and after the stop."
  (let* ((session (backend-session backend))
         (graphics (and session (session-graphics session))))
    (flet ((alive (thing) (if thing 1 0)))
      (list :windows (alive (and session (session-window session)))
            :targets (alive (and session (session-target session)))
            :gl-contexts (if graphics (count-gl-contexts graphics) 0)
            :contexts (alive (and graphics (graphics-context graphics)))
            :renderers (alive (and session (session-renderer session)))
            :measurers (alive (and session (session-renderer session)))
            :cursors (if session (length (session-cursors session)) 0)
            :adapters (alive (and session (bridge-adapter (session-bridge session))))))))

(defun impeller-frame-statistics (backend)
  "What BACKEND has drawn, a fresh plist: :FRAMES, how many; :WAKES, how often the wait for an
event ended with one; :UPDATE, :DRAW and :SWAP, each (LAST WORST) in milliseconds. :UPDATE is the
work of the turn up to the finished draw list: events, messages, commit and layout. :SWAP has the
wait for the display in it. Any thread may ask. The counts go on over a stop and a new start."
  (copy-tree (statistics backend)))

(defmethod ui:backend-capabilities ((backend impeller-backend))
  (list* :capture :image (call-next-method)))

(defmethod ui:backend-requires-main-thread-p ((backend impeller-backend))
  #+darwin t
  #-darwin nil)

;;; ---- work ----

(defvar *working* nil
  "True while this thread is at work for a backend. The event watch then leaves a new size alone:
it is one the work itself asked for.")

(defvar *in-watch* nil
  "True inside the event watch, where SDL cannot be closed.")

(defmacro with-native-work (&body body)
  "BODY with the float traps masked, SDL's and Impeller's drivers compute with them, and marked as
work of the backend."
  `(sdl3:with-sdl3-float-traps
     (let ((*working* t)) ,@body)))

;;; ---- the end ----

(defmacro release ((place variable) &body body)
  "BODY with VARIABLE bound to what PLACE held, unless that is NIL. PLACE is empty before BODY
runs: after an error a thing may be left over, but nothing is freed twice."
  `(let ((,variable (shiftf ,place nil)))
     (when ,variable ,@body)))

(defun call-each (functions)
  "Call each of FUNCTIONS, also after an error in one."
  (when functions
    (unwind-protect (funcall (first functions))
      (call-each (rest functions)))))
