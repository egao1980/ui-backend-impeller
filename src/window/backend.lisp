(in-package #:ui-backend-impeller)

;;; What there is: the backend with its options, the host the core asks, and the session, which
;;; holds everything that lives between a start and a stop. A native thing is alive exactly when
;;; its slot of the session is not NIL.

(defclass os-window ()
  ((pointer :initarg :pointer :reader window-pointer :documentation "The SDL_Window.")
   (id :initarg :id :reader window-id)
   (target :initform nil :accessor window-target :documentation "What its frames are drawn into.")
   ;; which node, where every window node has a window; NIL where one window shows whichever is shown
   (path :initform nil :accessor window-path
         :documentation "The key path of its window node; NIL also when the node has gone.")
   (node :initform nil :accessor window-node
         :documentation "The handle of its window node, from the end of the commit that brought it.")
   ;; what it was told
   (applied :initform '() :accessor window-applied
            :documentation "A plist of the props the window has.")
   (shown-p :initform nil :accessor window-shown-p)
   (own-pixels :initform nil :accessor window-own-pixels
               :documentation "The size, (WIDTH HEIGHT), this backend asked for last, or NIL when
a person gave the window another one since.")
   (pixels :initarg :pixels :accessor window-pixels
           :documentation "The last size of the window, (WIDTH HEIGHT), that was not empty.")
   ;; frames
   (owed-p :initform nil :accessor window-owed-p)
   (retry-at :initform nil :accessor window-retry-at
             :documentation "There was nothing to draw on: the internal real time from which on it is
tried again, or NIL.")
   (drawn-pixels :initform nil :accessor window-drawn-pixels
                 :documentation "The size, (WIDTH HEIGHT), of the last frame.")
   (minimised-p :initform nil :accessor window-minimised-p)
   (covered-p :initform nil :accessor window-covered-p
              :documentation "True while the system says that nothing of it can be seen, where that
means that there is nothing to draw on.")
   (typing :initform nil :accessor window-typing
           :documentation "The text input the core wants in it, (TYPE MULTILINE), or NIL for none.")
   (drop :initform '() :accessor window-drop
         :documentation "What came so far of what a person drops: a plist of :X, :Y, :PATHS and :TEXTS.")
   (bridge :initform (make-instance 'bridge) :reader window-bridge
           :documentation "To the assistive clients."))
  (:documentation "A window of the system and what belongs to it alone."))

(defclass session ()
  ((run :initarg :run :reader session-run)
   (many-p :initarg :many-p :reader session-many-p
           :documentation "True when every window node has a window of its own.")
   (sdl-p :initform nil :accessor session-sdl-p
          :documentation "True when this session opened SDL and so has to close it.")
   (windows :initform '() :accessor session-windows
            :documentation "In the order of the tree; a list that is never changed in place. It is
never empty while the session is open: where no window node shows, one window waits.")
   (graphics :initform nil :accessor session-graphics :documentation "What draws.")
   (renderer :initform nil :accessor session-renderer :documentation "It owns the measurer.")
   (watch :initform nil :accessor session-watch :documentation "The token of the event watch.")
   (cursors :initform '() :accessor session-cursors :documentation "(SHAPE . POINTER) each.")
   (nodes :initform (make-hash-table) :reader session-nodes
          :documentation "By handle, the props of each mounted window node, an alist.")
   ;; frames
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
   ;; trays
   (trays :initform '() :accessor session-trays
          :documentation "A SHOWN-TRAY each, in the order of the tree.")
   (no-tray-p :initform nil :accessor session-no-tray-p
              :documentation "True when the system refused to make a tray.")
   (chosen :initform '() :accessor session-chosen
           :documentation "The key paths a person chose in the trays, newest first.")
   ;; the assistive clients
   (whole-p :initform nil :accessor session-whole-p
            :documentation "False before the first commit is over, and while the tree is changed.")
   (trouble :initform nil :accessor session-trouble
            :documentation "The first error of a bridge, (LOST CONDITION) with what it cost, :TREE or
:REQUEST, or NIL.")
   (told-p :initform nil :accessor session-told-p :documentation "True when it was warned of."))
  (:documentation "An open run: its windows and what they share."))

;;; ---- which window ----

(defun call-in-window (session window function)
  "Call FUNCTION with no argument while the core means the window node of WINDOW -> its values, or
NIL and no call when that node does not show."
  (cond ((not (session-many-p session)) (funcall function))
        ((window-path window)
         (core:call-with-rendered-window (session-run session) (window-path window) function))))

(defmacro in-window ((session window) &body body)
  "BODY by CALL-IN-WINDOW."
  `(call-in-window ,session ,window (lambda () ,@body)))

(defun window-at (session path)
  "The window of the window node at PATH, or NIL."
  (if (session-many-p session)
      (find path (session-windows session) :key #'window-path :test #'equal)
      (and (equal path (core:rendered-window (session-run session)))
           (first (session-windows session)))))

(defun meant-window (session)
  "The window of the window node the core means now, or NIL."
  (if (session-many-p session)
      (let ((path (core:rendered-window (session-run session))))
        (and path (window-at session path)))
      (first (session-windows session))))

(defclass impeller-host (core:rendered-host)
  ((backend :initform nil :accessor host-backend))
  (:documentation "SDL as the host of the core: the scale of the window, the system's appearance,
cursors and clipboard, and a measurer of the fonts Impeller draws with. With no window open it
answers what a plain UI-BACKEND-RENDERED:RENDERED-HOST does."))

(defgeneric impeller-backend-visible-p (backend)
  (:documentation "The VISIBLE that BACKEND was made with: false when its window stays hidden."))

(defclass impeller-backend (core:rendered-backend)
  ((visible-p :initarg :visible-p :reader impeller-backend-visible-p)
   (many-p :initarg :many-p :reader many-windows-p :documentation "True with the windows :ALL.")
   (follow-system-p :initarg :follow-system-p :reader follow-system-p
                    :documentation "True with the scheme :SYSTEM.")
   (frame-hook :initarg :frame-hook :reader frame-hook)
   (made-width :initarg :made-width :reader made-width
               :documentation "What the maker gave as WIDTH; the core's own slot changes.")
   (made-height :initarg :made-height :reader made-height)
   (icons :initarg :images :reader backend-icons
          :documentation "The function IMAGES, for the icons of the trays.")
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
  (:documentation "A backend in SDL3 windows drawn with Impeller. It is a
UI-BACKEND-RENDERED:RENDERED-BACKEND, and every function of that package works on its run. Make
one with MAKE-IMPELLER-BACKEND."))

(defun make-impeller-backend (&key (visible t) (windows :one) width height theme (scheme :system)
                                images rules frame-hook)
  "An IMPELLER-BACKEND. Nothing is opened before a run starts on it. VISIBLE: a boolean; NIL
keeps the windows hidden for good and makes no tray, and everything else works as with shown ones,
frames too. WINDOWS: :ONE, one window that shows one window node at a time, or :ALL, a window for
each visible window node. WIDTH and HEIGHT: a window in units, NIL for the shown window's own or its
content's. THEME: a CANVAS:THEME. SCHEME: :SYSTEM, which follows the system, :LIGHT or :DARK.
IMAGES: a function from an asset name to a source CANVAS:DRAW-IMAGE takes, or NIL; the icon of a
tray may be an IMAGE:IMAGE too. RULES: by default UI-BACKEND-RENDERED:RENDERED-RULES. FRAME-HOOK: a
function of the run that is called on the UI thread after each frame, or NIL; it may call
UI:UI-CAPTURE. A wrong value is a TYPE-ERROR."
  (check-type visible boolean)
  (check-type windows (member :one :all))
  (check-type scheme (member :system :light :dark))
  (check-type frame-hook (or null function))
  (let* ((host (make-instance 'impeller-host))
         (backend (make-instance 'impeller-backend
                                 :visible-p visible :many-p (eq windows :all)
                                 :frame-hook frame-hook
                                 :follow-system-p (eq scheme :system)
                                 :made-width width :made-height height
                                 :host host :width width :height height :theme theme
                                 ;; NIL: the core asks the host at each start
                                 :scheme (unless (eq scheme :system) scheme)
                                 :images images :rules rules)))
    (setf (host-backend host) backend)
    backend))

(defun impeller-window (backend &optional key-path)
  "The SDL_Window pointer of the window node at KEY-PATH, or NIL when it has none. With no KEY-PATH
that of the active window, or of the only one, or NIL when none is open. With KEY-PATH, and with
the windows :ALL, on the UI thread only."
  (let* ((session (backend-session backend))
         (window (and session
                      (if key-path (window-at session key-path) (meant-window session)))))
    (and window (window-pointer window))))

(defun impeller-backend-resources (backend)
  "How many native things of BACKEND are alive, a fresh plist: :WINDOWS, :TARGETS (what frames are
drawn into: a framebuffer or a Metal layer), :GL-CONTEXTS (none with Metal), :CONTEXTS
(Impeller's), :RENDERERS, :MEASURERS, :CURSORS, :ADAPTERS (for assistive clients) and :TRAYS. All
are 0 before a start and after the stop."
  (let* ((session (backend-session backend))
         (windows (and session (session-windows session)))
         (graphics (and session (session-graphics session))))
    (flet ((alive (thing) (if thing 1 0)))
      (list :windows (length windows)
            :targets (count-if #'window-target windows)
            :gl-contexts (if graphics (count-gl-contexts graphics) 0)
            :contexts (alive (and graphics (graphics-context graphics)))
            :renderers (alive (and session (session-renderer session)))
            :measurers (alive (and session (session-renderer session)))
            :cursors (if session (length (session-cursors session)) 0)
            :adapters (count-if #'bridge-adapter windows :key #'window-bridge)
            :trays (if session (length (session-trays session)) 0)))))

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
