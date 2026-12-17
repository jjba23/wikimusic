;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The container image is four files that have to agree with each other and
;;; with the server: `Containerfile' builds it, `compose.yaml' runs it,
;;; `packaging/container/serve' is its entry point, and `.dockerignore' decides
;;; what of the checkout reaches it.  None of them is read by the test suite
;;; when the server runs, so they are read here, the way a reviewer reads them:
;;;
;;;   - the port the image exposes is the port conf/production.conf names, or a
;;;     container that starts is a port nobody reaches;
;;;
;;;   - the state files the entry point opens are the ones the image links into
;;;     the checkout and `compose.yaml' mounts, or a deployment's database and
;;;     keys are read from inside the image, where there are none;
;;;
;;;   - every tarball the build fetches from the network is verified by its
;;;     SHA-256 before it is unpacked, or the build trusts whatever answered;
;;;
;;;   - `.dockerignore' leaves a deployment's own `env.scm' and databases out
;;;     of the build context: a key in the image is a key in an image anybody
;;;     who pulls it holds.
;;;
;;; What is not checked here is the build itself -- it needs a container engine
;;; and a network, and neither is part of the suite.  What is checked is the
;;; agreement between the files, which is what a build cannot tell you when it
;;; succeeds.

(define-module (veritas unit container-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-13)
  #:export (spec))

(define (read-file path)
  "Return the whole of PATH as text."
  (call-with-input-file path get-string-all))

(define (contains? text needle)
  (and (string-contains text needle) #t))

(define (line-starting-with text prefix)
  "Return the first line of TEXT that starts with PREFIX, without its newline.

The line is trimmed first: a compose file indents its entries, and a
configuration a table needs the value of out of is written the same way."
  (let loop ((lines (string-split text #\newline)))
    (cond ((null? lines) #f)
          ((string-prefix? prefix (string-trim-both (car lines)))
           (string-trim-both (substring (string-trim-both (car lines))
                                        (string-length prefix))))
          (else (loop (cdr lines))))))

(define containerfile (read-file "Containerfile"))
(define compose (read-file "compose.yaml"))
(define dockerignore (read-file ".dockerignore"))
(define serve (read-file "packaging/container/serve"))
(define production-conf (read-file "conf/production.conf"))

;; Where a deployment's own files are mounted, as the compose file says:
;; "- ${WIKIMUSIC_STATE:-/srv/wikimusic}:/etc/wikimusic" is a volume, and the
;; side after the last colon is the path inside the container.
(define state-directory
  (let ((volume (line-starting-with compose "- ${WIKIMUSIC_STATE")))
    (and volume
         (let ((parts (string-split volume #\:)))
           (car (reverse parts))))))

(define container-suite
  (suite "The container image, and the files it has to agree with"
    (test "the image exposes the port the production configuration listens on"
      (let ((port (line-starting-with production-conf "host.port =")))
        (assert-equal #:name "the production port is named"
          #:expect #t #:got (if port #t #f))
        (assert-equal #:name "EXPOSE is that port"
          #:expect (string-append "EXPOSE " port)
          #:got (string-append "EXPOSE "
                               (or (line-starting-with containerfile "EXPOSE ")
                                   "none")))))

    (test "the entry point is the checkout's own, and the checkout is /app"
      (assert-true (contains? containerfile
                              "ENTRYPOINT [\"/app/serve\"]")
        #:name "ENTRYPOINT is /app/serve")
      (assert-true (contains? containerfile "WORKDIR /app")
        #:name "WORKDIR is /app")
      (assert-true (contains? containerfile
                              "COPY packaging/container/serve /app/serve")
        #:name "the entry point is the committed script")
      (assert-true (contains? serve "conf/production.conf")
        #:name "the server is started with conf/production.conf"))

    (test "the state directory is mounted, linked and opened in one place"
      (assert-equal #:name "compose mounts the state directory"
        #:expect "/etc/wikimusic"
        #:got (or state-directory "none"))
      (for-each (lambda (name)
                  (assert-true (contains? containerfile
                                          (format #f "ln -s ~a/~a /app/~a"
                                                  state-directory name name))
                    #:name (format #f "/app/~a is linked from the state directory"
                                   name)))
                '("env.scm" "wikimusic.db"))
      (assert-true (contains? serve
                              (format #f "--connection ~a/wikimusic.db"
                                      state-directory))
        #:name "migrate opens the database the image links"))

    (test "every tarball the build fetches is verified before it is used"
      (let* ((fetches (filter (lambda (line)
                                (string-prefix? "ADD http" line))
                              (string-split containerfile #\newline)))
             (checks (filter (lambda (line)
                               (contains? line "sha256sum -c -"))
                             (string-split containerfile #\newline))))
        (assert-equal #:name "the build fetches the libraries from the network"
          #:expect #t #:got (if (pair? fetches) #t #f))
        (assert-equal #:name "every fetched tarball has its own checksum"
          #:expect (length fetches)
          #:got (length checks))))

    (test "the build does not need Guix"
      (for-each (lambda (line)
                  (assert-true (not (and (string-prefix? "RUN" line)
                                         (contains? line "guix")))
                    #:name "no RUN in the Containerfile calls guix"))
                (string-split containerfile #\newline)))

    (test "the build context leaves a deployment's own files out"
      (for-each (lambda (pattern)
                  (assert-true (contains? dockerignore pattern)
                    #:name (format #f ".dockerignore keeps ~a out of the image"
                                   pattern)))
                '("env.scm" "*.db")))

    (test "the image a local build names is the one compose runs"
      (assert-true (contains? compose "image: localhost/wikimusic:latest")
        #:name "compose runs localhost/wikimusic:latest")
      (assert-true (contains? (read-file "maak.scm")
                              "\"localhost/wikimusic\"")
        #:name "the build task tags localhost/wikimusic"))))

(define (spec)
  (veritas-run container-suite))
