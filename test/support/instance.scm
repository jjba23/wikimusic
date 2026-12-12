;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; What a spec does when the thing it is proving is an *instance*: the site,
;;; running, over a database of its own, on a port of its own.
;;;
;;; The unit specs never need one.  Everything they prove is a value they can
;;; build in the process they run in -- a page, a statement, a row shape.  An
;;; instance is the other half: the framework's own pool opening a database,
;;; the router answering a request, the status page a browser is served when
;;; no route matches.  None of that can be reached from a value, and all of it
;;; is what the project actually ships.
;;;
;;; An instance is therefore a directory, and everything it owns lives in it:
;;; the database (`wikimusic.db', which is where a deployment keeps its data),
;;; the configuration that names it, and the log the server writes.  The
;;; directory is made under `/tmp' and removed when the spec is done, so a run
;;; leaves nothing behind and two runs cannot read each other's rows.
;;;
;;; The configuration is this project's own `conf/artanis.conf' with three
;;; lines replaced -- the database, the pool size and the port -- so a spec
;;; runs against the same settings a deployment does, and a setting added to
;;; that file reaches the specs without being copied here.
;;;
;;; The port is one the kernel chose: a socket is bound to port 0 and the port
;;; it was given is read back, which is the only way two instances, or an
;;; instance and a developer's own server, can be sure of not meeting.  The
;;; server is `art work', started the way `maak server' starts it, in a child
;;; process: the framework's server takes the process it runs in, and a spec
;;; that hosted it would have no process left to assert in.
;;;
;;; It is a module of its own, and not under `test/veritas/integration/',
;;; because it is not a spec: the runner discovers every Scheme file under the
;;; test tree it is pointed at and calls an entrypoint named `spec' in each,
;;; and a file that holds only helpers has none to call.  `maak test-integration'
;;; puts `./test' on the load path, so a spec imports it as `(support instance)'.

(define-module (support instance)
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 iconv)
  #:use-module (ice-9 match)
  #:use-module (ice-9 textual-ports)
  #:use-module ((rnrs bytevectors) #:select (bytevector?))
  #:use-module (srfi srfi-9)
  #:use-module (srfi srfi-11)
  #:use-module (web client)
  #:use-module (web response)
  #:export (<instance> instance? new-instance instance-directory
                       instance-database instance-conf instance-port
                       instance-log migrate! start! stop! delete!
                       answer post-answer post-answer-with-headers
                       post-json-with-headers
                       sql! sql-output
                       wait-until-serving!
                       call-with-database call-with-serving-instance))

(define-record-type <instance>
  (make-instance directory database conf port log pid)
  instance?
  (directory instance-directory)
  (database instance-database)
  (conf instance-conf)
  (port instance-port)
  (log instance-log)
  ;; The child `art work' runs in, once it has been started.
  (pid instance-pid set-instance-pid!))

;;; ====== The directory, the database, the port ======

(define (free-port)
  "Return a TCP port nothing is listening on.

A socket is bound to port 0, which asks the kernel for one it knows is free,
and the port it answered with is read back.  The socket is closed before the
port is handed out, so the two are never the same port at the same time; the
window between the two is the one any port-picking has."
  (let ((socket-address (socket PF_INET SOCK_STREAM 0)))
    (bind socket-address AF_INET INADDR_LOOPBACK 0)
    (let ((port (vector-ref (getsockname socket-address) 2)))
      (close-port socket-address)
      port)))

(define (write-conf directory port)
  "Write a configuration into DIRECTORY, and return its path.

It is the project's own `conf/artanis.conf' with the two lines an instance has
to disagree with a deployment about: the database it opens (`db.name', which
`(artanis db)' reads as a base name and completes to `.db'), and the port it
listens on.  Every other setting is the one the file carries -- the pool size
included -- so a spec runs on the settings the project ships."
  (let ((conf (string-append directory "/artanis.conf"))
        (database (string-append directory "/wikimusic")))
    (call-with-output-file conf
                           (lambda (out)
                             (for-each (lambda (line)
                                         (cond
                                           [(string-prefix? "db.name" line)
                                            (format out "db.name = ~a~%" database)]
                                           [(string-prefix? "host.port" line)
                                            (format out "host.port = ~a~%" port)]
                                           [else
                                             (display line out)
                                             (newline out)]))
                                       (string-split (call-with-input-file "conf/artanis.conf"
                                                                           get-string-all)
                                                     #\newline))))
    conf))

(define (new-instance)
  "Make an instance: a directory of its own, a database inside it, and a
configuration that names both."
  (let* ((directory (mkdtemp "/tmp/wikimusic-instance-XXXXXX"))
         (port (free-port)))
    (make-instance directory
                   (string-append directory "/wikimusic.db")
                   (write-conf directory port)
                   port
                   (string-append directory "/server.log")
                   #f)))

;;; ====== Running a program, and the instance ======

(define (spawn! log . argv)
  "Fork, point the child's standard streams at LOG and `/dev/null', and exec
ARGV.  Return the child's pid.

The child is handed the argument list rather than a command line: nothing in
it is ever read by a shell, so a path with a space in it stays one argument."
  (let ((pid (primitive-fork)))
    (if (zero? pid)
      (begin
        ;; The child sees what a service sees: no terminal to read from, and
        ;; its output going to a file no one has to keep up with.
        (let ((in (open-fdes "/dev/null" O_RDONLY))
              (out (open-fdes log (logior O_WRONLY O_CREAT O_TRUNC) #o644)))
          (dup2 in 0)
          (dup2 out 1)
          (dup2 out 2))
        (apply execlp (car argv) argv)
        ;; `execlp' only returns when the program could not be run at all.
        (exit 1))
      pid)))

(define (run! log . argv)
  "Run ARGV to completion with its output in LOG, and return its exit status."
  (let ((status (waitpid (apply spawn! log argv) 0)))
    (status:exit-val (cdr status))))

(define (migrate! instance)
  "Create INSTANCE's schema, the way a deployment's first run does.

The migrations are the schema of record -- `maak migrate' applies the same
files with the same tool -- so an instance that starts from them is an
instance that starts from what a deployment has, and the tables the models
declare are already there when the server looks for them."
  (let* ((log (string-append (instance-directory instance) "/migrate.log"))
         (status (run! log
                       "mutastructura"
                       "--database" "sqlite3"
                       "--connection" (instance-database instance)
                       "--migrations" "resources/migrations/sqlite")))
    (unless (zero? status)
      (error "the migrations did not apply; the tool's output is" log))
    instance))

(define (start! instance)
  "Start INSTANCE's server, and return the instance."
  (set-instance-pid! instance
                     (spawn! (instance-log instance)
                             "art" "work" "-c" (instance-conf instance)))
  instance)

(define (stop! instance)
  "Stop INSTANCE's server, and wait for the child to be gone.

A server that has already gone is not an error: this runs in the unwind of a
spec, and it must not be the thing that reports the failure."
  (match (instance-pid instance)
    (#f #t)
    (pid (catch #t (lambda () (kill pid SIGTERM)) (lambda args #t))
         (catch #t (lambda () (waitpid pid 0)) (lambda args #t))
         (set-instance-pid! instance #f)
         #t)))

(define (delete! instance)
  "Remove INSTANCE's directory, and everything the run put in it."
  (system* "rm" "-rf" (instance-directory instance)))

;;; ====== Asking an instance a question ======

(define (body-as-string body)
  "Return BODY as the text a spec can look in.

The client decodes the bodies it knows are text and hands back a bytevector
for the ones it does not -- `application/json' among them -- so a spec that
only accepted strings would find the whole REST API empty."
  (cond
    [(string? body) body]
    [(bytevector? body) (bytevector->string body "UTF-8")]
    [else ""]))

(define (answer instance path)
  "Return `(CODE . BODY)' for the request PATH answers, or #f when the
instance cannot be reached at all.

A status that is not 2xx is an answer, not a failure: the framework renders
404 and 500 itself, and what those pages say is what these specs are about.

No `accept-language' is sent: the pages are translated, the text domain falls
back to the English a page is written in, and the header's own shape is one
the client validates hard enough that asking for it by name is a way of not
making the request at all."
  (catch #t
         (lambda ()
           (let-values (((response body)
                         (http-get (format #f "http://127.0.0.1:~a~a"
                                           (instance-port instance)
                                           path))))
             (cons (response-code response) (body-as-string body))))
         (lambda args #f)))

;; A form is submitted, not fetched, so a spec that asks what a reader gets
;; back from one posts the body a browser posts.  The body is the bytes a form
;; would send, url-encoded, and the answer is read the same way `answer' reads
;; a page: a status that is not 2xx is still an answer.
(define* (post-answer-with-headers instance path body #:key cookie)
  "Return `(CODE HEADERS BODY)' for BODY posted to PATH, or #f when the
instance cannot be reached at all.

A redirect's own words are in its headers and not in its body -- it has none
-- so a spec that proves *where* a submission is sent has to read them.  A
COOKIE is the line a browser would send, for a spec that has signed in."
  (catch #t
         (lambda ()
           (let-values (((response body)
                         (http-post (format #f "http://127.0.0.1:~a~a"
                                            (instance-port instance)
                                            path)
                                    #:body body
                                    #:headers (append '((content-type
                                                         . (application/x-www-form-urlencoded)))
                                                     (if cookie
                                                       `((cookie . ,cookie))
                                                       '())))))
             (list (response-code response)
                   (response-headers response)
                   (body-as-string body))))
         (lambda args #f)))

;; A JSON client and a browser's form disagree on the content type, and the
;; API reads a body only when it is told the body is JSON.  This is the same
;; request `post-answer-with-headers' makes, with that one header changed.
(define* (post-json-with-headers instance path body #:key cookie)
  "Return `(CODE HEADERS BODY)' for the JSON BODY posted to PATH, or #f."
  (catch #t
         (lambda ()
           (let-values (((response body)
                         (http-post (format #f "http://127.0.0.1:~a~a"
                                            (instance-port instance)
                                            path)
                                    #:body body
                                    #:headers (append '((content-type
                                                         . (application/json)))
                                                     (if cookie
                                                       `((cookie . ,cookie))
                                                       '())))))
             (list (response-code response)
                   (response-headers response)
                   (body-as-string body))))
         (lambda args #f)))

;; A spec that needs an account or a row writes it with the tool a deployment
;; uses, against the instance's own database: a signed-in reader is what these
;; cases are about, and a registration would wait on a mail the suite does not
;; serve (see `registration-spec.scm' for the flow that is about registering).
;; A statement the database refuses raises rather than answering as if it had
;; run: the instance specs write #f as the proof that a refused request wrote
;; nothing, and a locked database, or a statement with a typo in it, must not
;; pass as that proof.  The child's own message is on the terminal, next to the
;; statement the error names, which is the pair a failing case is read as.
(define (refused! statement status)
  "Raise unless STATUS is a `sqlite3' child that exited zero, naming
STATEMENT."
  (unless (zero? status)
    (error "the database refused a statement" statement status)))

(define (sql! instance statement)
  "Run STATEMENT against INSTANCE's database, and answer #t when it was
accepted; a statement the database refused raises."
  (refused! statement
            (system* "sqlite3" (instance-database instance) statement))
  #t)

(define (sql-output instance statement)
  "Return the first line STATEMENT answers for INSTANCE's database, or #f when
it matched no row; a statement the database refused raises."
  (let* ((port (open-pipe* OPEN_READ "sqlite3" (instance-database instance)
                           statement))
         (line (read-line port))
         (status (close-pipe port)))
    (refused! statement status)
    (if (eof-object? line) #f line)))

(define (post-answer instance path body)
  "Return `(CODE . BODY)' for BODY posted to PATH, or #f when the instance
cannot be reached at all."
  (let ((answer (post-answer-with-headers instance path body)))
    (and answer (cons (car answer) (caddr answer)))))

(define (wait-until-serving! instance seconds)
  "Wait until INSTANCE serves its front page, and return that answer.

Returns #f when nothing served within SECONDS.  The wait is for the *page* and
not for the socket: `art work' binds its port before it has loaded the
controllers, so a request that arrives while it is still reading the tree
waits on its own read and is answered with a 408, and a boot is therefore
several answers long rather than one.  Only a 200 means the instance is up.

The deadline is wall time and not a count of tries, because a try can take the
framework's read timeout to come back."
  (let ((deadline (+ (current-time) seconds)))
    (let loop ((served (answer instance "/")))
      (cond
        [(and served (eqv? (car served) 200)) served]
        [(>= (current-time) deadline) #f]
        [else (sleep 2) (loop (answer instance "/"))]))))

;;; ====== An instance for the length of a call ======

(define (call-with-database thunk)
  "Call THUNK with an instance's directory and configuration, and remove it
afterwards.

No server is started: this is for a spec that drives the framework's database
layer itself, in the process it runs in."
  (let ((instance (new-instance)))
    (dynamic-wind
      (lambda () #t)
      (lambda () (thunk instance))
      (lambda () (delete! instance)))))

(define (call-with-serving-instance thunk)
  "Call THUNK with an instance that is serving, and take it down afterwards.

The schema is applied and the server started before THUNK runs, and the server
is stopped and the directory removed when it returns or raises -- a spec that
fails must not leave a process listening on the machine."
  (let ((instance (new-instance)))
    (dynamic-wind
      (lambda () #t)
      (lambda ()
        (migrate! instance)
        (start! instance)
        (unless (wait-until-serving! instance 240)
          (error "the instance never answered; its log is"
                 (instance-log instance)))
        (thunk instance))
      (lambda ()
        (stop! instance)
        (delete! instance)))))
