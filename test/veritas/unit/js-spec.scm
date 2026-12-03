;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The scripts a page carries are TypeScript sources in `src/js', compiled into
;;; `pub/js' by `maak js'.  The compiled files are checked in because they are
;;; what an instance serves -- `build-asset-library' reads them when the shell is
;;; built, and a page inlines them -- so they are also files that can be
;;; forgotten: a script edited in `src/js' and never compiled is a page that runs
;;; the version before it, which is the one failure a compiler cannot report.
;;;
;;; This is the half that catches it.  The sources are compiled into a directory
;;; of their own and compared, byte for byte, with what is checked in: the file
;;; `maak js' would write and the file a reader is served are the same file, or
;;; this fails and names it.
;;;
;;; The compiler is the manifest's, so the suite that compiles is the suite
;;; `maak test' runs: a checkout without a TypeScript compiler cannot answer the
;;; question, and says so rather than passing.
;;;
;;;
;;; Code:

(define-module (veritas unit js-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (ice-9 ftw)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:export (spec))

(define source-directory "src/js")
(define compiled-directory "pub/js")

;;; Where the sources are compiled again.  It is a directory of this run's own,
;;; under `/tmp' rather than in the checkout, so a check leaves nothing behind and
;;; two suites running at once cannot read each other's output.
(define (fresh-compilation-directory)
  "Return an empty directory to compile the scripts into."
  (let ((directory (format #f "/tmp/wikimusic-js-check-~a" (getpid))))
    (when (file-exists? directory)
      ;; The compiler writes one file per script and nothing else, so the
      ;; directory is emptied a file at a time rather than a tree at a time.
      (for-each (lambda (name)
                  (unless (member name '("." ".."))
                    (delete-file (in-vicinity directory name))))
                (scandir directory))
      (rmdir directory))
    (mkdir directory)
    directory))

(define (scripts-in directory)
  "Return the names of the scripts DIRECTORY holds, without their extension.

A `.d.ts' file is a declaration rather than a script: it is read by the
compiler and writes nothing, so there is nothing to compile or to compare.
Sorted, so a failure names the same file every run."
  (sort (append-map (lambda (name)
                      (cond
                        [(string-suffix? ".d.ts" name) '()]
                        [(string-suffix? ".ts" name)
                         (list (string-drop-right name 3))]
                        [else '()]))
                    (scandir directory))
        string<?))

(define (compiled)
  "Return the scripts checked in under `pub/js', without their extension."
  (sort (append-map (lambda (name)
                      (if (string-suffix? ".js" name)
                          (list (string-drop-right name 3))
                          '()))
                    (scandir compiled-directory))
        string<?))

(define (compile-sources!)
  "Compile `src/js' into a directory of its own, and return it, or #f on failure.

The project is the one the task uses, so what is compiled here is what
`maak js' writes; only where it is written differs."
  (let ((directory (fresh-compilation-directory)))
    (catch #t
           (lambda ()
             (if (zero? (system* "tsc" "--project" "tsconfig.json"
                                 "--outDir" directory))
                 directory
                 #f))
           ;; A TypeScript compiler that is not installed is not a stylesheet
           ;; that has drifted: the test below says which it is.
           (lambda (key . args) #f))))

(define (read-file path)
  (call-with-input-file path get-string-all))

(define compilation
  (compile-sources!))

(define scripts-suite
  (suite "The scripts a page carries"
    (test "every source is compiled into the tree the instance serves"
      (for-each (lambda (name)
                  (assert-true (file-exists? (in-vicinity compiled-directory
                                                          (string-append
                                                           name ".js")))
                    #:name (format #f "pub/js/~a.js exists" name)))
                (scripts-in source-directory)))

    (test "every compiled script has a source it came from"
      (for-each (lambda (name)
                  (assert-true (file-exists? (in-vicinity source-directory
                                                          (string-append
                                                           name ".ts")))
                    #:name (format #f "src/js/~a.ts exists" name)))
                (compiled)))

    (test "the compiler is there to answer the question"
      ;; Without it the comparison below would read an empty directory and call
      ;; it agreement.
      (assert-true (if compilation #t #f)
        #:name "tsc compiled src/js"))

    (test "the checked-in script is what its source compiles to"
      ;; The comparison is byte for byte rather than by reading the two scripts:
      ;; a difference anywhere in a file is a difference in what a browser runs,
      ;; and the file is the compiler's to write.
      (when compilation
        (for-each (lambda (name)
                    (let ((written (in-vicinity compilation
                                                (string-append name ".js")))
                          (shipped (in-vicinity compiled-directory
                                                (string-append name ".js"))))
                      (assert-true (and (file-exists? written)
                                     (file-exists? shipped)
                                     (string=? (read-file written)
                                               (read-file shipped)))
                        #:name (format #f
                                       "pub/js/~a.js is the compile of src/js/~a.ts"
                                       name name))))
                  (scripts-in source-directory))))))

(define (spec)
  (veritas-run scripts-suite))
