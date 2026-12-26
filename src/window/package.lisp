(defpackage #:ui-backend-impeller
  (:documentation "A ui-protocol backend in an SDL3 window drawn with Impeller: the window, the
loop, frames, SDL's events for the core, clipboard, cursors and capture. The widgets, the layout
and the rules are the core's (ui-backend-rendered). The contract is \"UI3 contract, the window\" in
cl-stack's docs/capabilities/ui.md.")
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
   #:impeller-window #:impeller-backend-resources #:impeller-frame-statistics))
