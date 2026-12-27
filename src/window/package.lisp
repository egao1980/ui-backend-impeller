(defpackage #:ui-backend-impeller
  (:documentation "A ui-protocol backend in SDL3 windows drawn with Impeller: the windows, the loop,
frames, SDL's events for the core, clipboard, cursors, drops, trays, capture and the accessibility
tree for screen readers. The widgets, the layout and the rules are the core's (ui-backend-rendered).
The contracts are \"UI3 contract, the window\", \"UI5 contract, the window (AccessKit on Windows)\" and
that of UI6 in cl-stack's docs/capabilities/ui.md.")
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui)
                    (#:core #:ui-backend-rendered)
                    (#:canvas #:canvas-protocol)
                    (#:renderer #:canvas-backend-impeller)
                    (#:impeller #:cl-stack-impeller)
                    (#:sdl3 #:cl-stack-sdl3)
                    (#:sdl #:cl-stack-sdl3.ffi)
                    (#:image #:image-protocol)
                    (#:bt #:bordeaux-threads-2))
  (:export
   #:impeller-backend #:make-impeller-backend #:impeller-backend-visible-p
   #:impeller-host
   #:impeller-event
   #:impeller-window #:impeller-backend-resources #:impeller-frame-statistics
   ;; accessibility
   #:impeller-accessibility-data #:impeller-accessibility-request
   #:impeller-accessibility-statistics
   #:impeller-trays))
