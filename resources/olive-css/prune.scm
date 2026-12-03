;;; wikimusic - the free music knowledge encyclopaedia
;;;
;;; SPDX-License-Identifier: MIT
;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Prune the Olive CSS stylesheet down to the classes this project names, and
;;; write it where the pages read it from.  `maak olive-css' fetches the release
;;; stylesheet and then runs this, inside the manifest shell:
;;;
;;;   guile -L ./lib -L . resources/olive-css/prune.scm
;;;
;;; The scan, the file it reads and the file it writes are `(wikimusic
;;; olive-css)', which the test suite reads too, so there is one place for them.
;;; The report that follows the prune is the half worth acting on: a name that
;;; asks for an opacity step the framework does not generate paints nothing, so
;;; it fails the build and names the class; the other names no sheet defines are
;;; hooks, icons and Org markup, and are counted rather than listed.
;;;
;;;
;;; Code:

(use-modules (ice-9 format)
             (srfi srfi-1)
             (srfi srfi-13)
             (wikimusic olive-css))

(define result (prune-stylesheet!))

(format #t "olive-css: ~a classes, ~a -> ~a bytes in ~a~%"
        (assoc-ref result 'used-classes)
        (assoc-ref result 'input-bytes)
        (assoc-ref result 'output-bytes)
        (assoc-ref result 'destination))

(define steps (unsupported-steps))

(define rest (lset-difference string=? (undefined-classes) steps))

(format #t "olive-css: ~a name(s) no stylesheet defines (hooks, icons, Org markup, and the classes the framework's own inline sheet paints)~%"
        (length rest))

;; A class that asks for a step the framework does not generate paints nothing,
;; and the page it is on is silently missing a tint rather than broken.  The
;; stylesheet is written, and the build says which class to change.
(unless (null? steps)
  (format (current-error-port)
          "olive-css: ~a class(es) ask for an opacity step no stylesheet has: ~a~%"
          (length steps)
          (string-join (sort steps string<?) " "))
  (format (current-error-port)
          "olive-css: the steps are 1, 5, 10, 25, 50, 75, 90 and 95~%")
  (exit 1))
