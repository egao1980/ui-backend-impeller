(in-package #:ui-backend-impeller/tests)

;;; Moving, selecting and hitting on real paragraphs. The fonts are the machine's: the cases state
;;; rules and count clusters, which were counted by hand; no width is written down.

(defparameter +scripts+
  (list (list "Latin" "Hello, world" 12 :ltr)
        (list "a ligature" "office fi" 9 :ltr)
        (list "accents of their own" (code-text #x65 #x301 #x78 #x61 #x308) 3 :ltr)
        (list "Cyrillic" "Привет" 6 :ltr)
        (list "Chinese and Japanese" (code-text #x4F60 #x597D #x3042 #x30AB) 4 :ltr)
        (list "a family and a flag"
              (code-text #x61 #x1F468 #x200D #x1F469 #x200D #x1F467 #x1F1EB #x1F1F7 #x62) 4 :ltr)
        (list "Hebrew" (code-text #x5E9 #x5DC #x5D5 #x5DD) 4 :rtl)
        (list "Hebrew in Latin" (code-text #x61 #x62 #x20 #x5E9 #x5DC #x5D5 #x20 #x63 #x64) 9 :mixed)
        (list "Latin and digits in Hebrew"
              (code-text #x5E9 #x5DC #x20 #x61 #x62 #x20 #x31 #x32 #x20 #x5DD) 10 :mixed)
        (list "digits in Arabic" (code-text #x628 #x20 #x31 #x32 #x20 #x628) 6 :mixed)
        (list "Arabic" (code-text #x633 #x628 #x628) 3 :rtl))
  "(TITLE TEXT CLUSTERS DIRECTION) each.")

(defun increasing-p (numbers) (loop for (a b) on numbers always (or (null b) (< a b))))

(deftest the-arrows-on-real-paragraphs
  (loop for (title text clusters direction) in +scripts+
        do (testing title
             (with-paragraphs (run (ui:text-input "t" :key "x" :value text))
               (walk run "ArrowLeft")
               (let* ((there (walk run "ArrowRight")) (back (walk run "ArrowLeft")))
                 (ok (= (length there) (1+ clusters)) "a step for each cluster")
                 (ok (increasing-p (mapcar #'second there)) "always to the right")
                 (ok (equal (mapcar #'second there) (reverse (mapcar #'second back)))
                     "and back over the same places")
                 (case direction
                   (:ltr (ok (increasing-p (mapcar #'first there)) "forward in the text"))
                   (:rtl (ok (increasing-p (mapcar #'first back))
                             "forward in the text is to the left"))))))))

(deftest a-selection-on-real-paragraphs
  (loop for (title text nil direction) in +scripts+
        do (testing title
             (with-paragraphs (run (ui:text-input "t" :key "x" :value text))
               (walk run "ArrowLeft")
               (let* ((places (mapcar #'second (walk run "ArrowRight")))
                      (left (first places)) (right (first (last places))))
                 (chord run "Ctrl+a")
                 (let ((boxes (core:rendered-selection-rectangles run +field+)))
                   (ok (= 1 (length boxes)) "all of it is one rectangle")
                   (ok (= (first (first boxes)) left))
                   (ok (<= (abs (- (+ (first (first boxes)) (third (first boxes))) right)) 1)))
                 (unless (eq direction :mixed)
                   ;; from one edge, a cluster more each time: the width is the caret's way
                   (chord run (if (eq direction :ltr) "Home" "End"))
                   (loop for x in (rest places)
                         do (chord run "Shift+ArrowRight")
                         always (let ((boxes (core:rendered-selection-rectangles run +field+)))
                                  (ok (and (= 1 (length boxes)) (= left (first (first boxes)))
                                           (<= (abs (- (+ left (third (first boxes))) x)) 1))
                                      "as wide as the caret went")))))))))

(deftest a-mixed-selection-is-in-pieces
  ;; the letters are 0 a, 1 b, 2 a space, 3 to 5 Hebrew; on screen they are 0 1 2 5 4 3
  (with-paragraphs (run (ui:text-input "t" :key "x"
                                           :value (code-text #x61 #x62 #x20 #x5E9 #x5DC #x5D5)))
    (let ((places (mapcar #'second (walk run "ArrowRight"))))
      (chord run "Home" "ArrowRight")
      (loop repeat 2 do (chord run "Shift+ArrowRight"))
      (ok (equal (core:rendered-text-selection run +field+) '(1 . 3)))
      (ok (= 1 (length (core:rendered-selection-rectangles run +field+))) "1 and 2")
      (chord run "Shift+ArrowRight")
      (ok (equal (core:rendered-text-selection run +field+) '(1 . 5))
          "over 5 to its other side, which is before it in the text")
      (let ((boxes (core:rendered-selection-rectangles run +field+)))
        (ok (= 2 (length boxes)) "1 2 and 4 3, without 5")
        (ok (= (first (first boxes)) (nth 1 places)))
        (ok (<= (abs (- (first (second boxes)) (nth 4 places))) 1))))))

(deftest a-point-on-real-paragraphs
  (loop for (title text) in +scripts+
        do (testing title
             (with-paragraphs (run (ui:text-input "t" :key "x" :value text))
               (walk run "ArrowLeft")
               (loop for (nil x y) in (walk run "ArrowRight")
                     always (progn
                              (core:rendered-input run (list :pointer-down :x x :y (+ y 5)
                                                                           :button :left :clicks 1))
                              (core:rendered-input run (list :pointer-up :x x :y (+ y 5)
                                                                         :button :left :clicks 1))
                              (ui:ui-run-step run)
                              (ok (<= (abs (- (second (place run)) x)) 1)
                                  "a press at a place of the caret is that place")))))))

(deftest where-real-paragraphs-begin
  (flet ((edges (text)
           (with-paragraphs (run (ui:text-input "t" :key "x" :value text) 400)
             (list (progn (chord run "Home") (second (place run)))
                   (progn (chord run "End") (second (place run)))))))
    (destructuring-bind (home end) (edges "abc")
      (ok (= home 30))
      (ok (< home end)))
    (destructuring-bind (home end) (edges (code-text #x5E9 #x5DC #x5D5 #x5DD))
      (ok (= home 369) "at the right end, the caret in the room")
      (ok (< end home)))))

(deftest wrapped-real-paragraphs
  (loop for (title word chord) in (list (list "Latin" "office " "ArrowRight")
                                        (list "Cyrillic" "Привет " "ArrowRight")
                                        (list "Chinese" (code-text #x4F60 #x597D) "ArrowRight")
                                        (list "Hebrew" (code-text #x5E9 #x5DC #x5D5 #x20) "ArrowLeft"))
        for text = (string-right-trim " " (format nil "~V@{~A~:*~}" 20 word))
        do (testing title
             (with-paragraphs (run (ui:textarea "t" :key "x" :value text :rows 15) 200)
               (let* ((places (walk run chord)) (rows (remove-duplicates (mapcar #'third places))))
                 (ok (< 2 (length rows)) "it wraps")
                 (ok (loop for (a b) on (mapcar #'third places) always (or (null b) (<= a b)))
                     "line after line")
                 (ok (loop for (a b) on (mapcar #'first places) always (or (null b) (<= a b)))
                     "forward in the text")
                 (ok (= (first (first (last places))) (length text)) "to its end")
                 (chord run "Ctrl+Home")
                 (ok (= (length (remove-duplicates (mapcar #'third (walk run "ArrowDown"))))
                        (length rows))
                     "down takes as many lines"))))))

(deftest editing-a-real-paragraph
  (with-paragraphs (run (ui:text-input "t" :key "x" :initial-value ""))
    (flet ((enter (text)
             (core:rendered-input run (list :text :text text))
             (ui:ui-run-step run)))
      (enter (code-text #x61 #x1F468 #x200D #x1F469 #x200D #x1F467))
      (enter (code-text #x65 #x301))
      (enter (code-text #x1F1EB #x1F1F7))
      (let ((lengths (cons (first (place run))
                           (loop repeat 5
                                 do (chord run "Backspace") collect (first (place run))))))
        ;; the flag, the accent, the e, the family, the a
        (ok (equal lengths '(10 8 7 6 1 0)))))))
