(in-package #:ui-backend-impeller)

;;; What the core tells and takes of accessibility, in the words of cl-stack-accesskit. No window
;;; and no native call: this file loads on every platform.
;;;
;;; Stubs of the contract "UI5 contract, the window (AccessKit on Windows)".

(defun not-implemented (name)
  (error "~S is not implemented." name))

(defun impeller-accessibility-data (answer &key update)
  "ANSWER of UI-BACKEND-RENDERED:RENDERED-ACCESSIBILITY-TREE as a tree of cl-stack-accesskit, or
with UPDATE one of RENDERED-ACCESSIBILITY-UPDATE as an update. The root of ANSWER has the id 0, in
every tree; with no root the answer is one window with nothing in it. A password field has the
value \"\", whatever is in it. A number that no double holds is left out. Pure: no window, no
native call."
  (declare (ignore answer update))
  (not-implemented 'impeller-accessibility-data))

(defun impeller-accessibility-request (request root)
  "REQUEST of cl-stack-accesskit as one UI-BACKEND-RENDERED:RENDERED-ACCESSIBILITY-ACT takes, or
NIL when the core has nothing for it. ROOT: the core's id of the root the client has, or NIL.
Pure."
  (declare (ignore request root))
  (not-implemented 'impeller-accessibility-request))

(defun impeller-accessibility-statistics (backend)
  "What assistive clients had of BACKEND, a fresh plist: :STATE, one of :CLOSED, :UNSUPPORTED,
:FAILED, :WAITING and :ACTIVE; how many :TREES and :UPDATES were given; how many requests were
performed (:REQUESTS), :REFUSED, and :DROPPED, which came when the queue was full or still waited at
the stop; :ERROR, the last error or NIL. Any thread may ask. The counts and the error go on over a
stop."
  (declare (ignore backend))
  (not-implemented 'impeller-accessibility-statistics))
