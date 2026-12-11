;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller login)

(import (wikimusic html)
  (kracht prelude)
  (wikimusic controller)
  (wikimusic env)
  (web uri)
  (wikimusic auth)
  (wikimusic sqlite util)
  (ice-9 string-fun)
  (app models users)
  (wikimusic sqlite user)
  (wikimusic domain user)
  (bewaking bewaking)
  (app views login))

;; Nothing imports `(app models password_reset)' any more: a reset link is a
;; sealed object with its own expiry, so there is no row to write.  The model
;; and the table it describes are left in place, unreferenced.

(get "/login"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (response-emit (:mime rc
                             (login-page (:i18n rc)
                                         #:is-logged-in (:cookies-value rc
                                                                        "x-bewaking-wikimusic"))))))

(post "/login"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((G_ (:i18n rc))
               (body (body-alist rc))
               (email (assoc-ref body "email"))
               (password (assoc-ref body "password"))
               ;; An empty body -- a submit button on its own, a client that
               ;; posted nothing -- asks about no address at all, and no
               ;; address is no account, which is the answer below.
               ;;
               ;; The row is read through the project's own repository and not
               ;; through the framework's model: a model query carries its
               ;; values to the driver as parameters, and this deployment's
               ;; driver has no bind step for them (see `trim-dbi-autoload' in
               ;; `manifest.scm').
               (u (and (string? email)
                       (not (string=? email ""))
                       (get-user-by-email (make-sqlite-user-repository rc)
                                          email))))
          ;; A refused sign-in says so on the page the reader lands back on.
          ;; The two ways to be refused -- no such address, wrong password --
          ;; are answered with the same sentence, so the form cannot be used
          ;; to ask which addresses have accounts here.
          (if (not u)
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/login?login_failed=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "could not sign you in")
                                                            #:body (G_
                                                                    "that email and password do not match an account")
                                                            #:duration-millis 8000)))
                         #:status 302)
            (let* ((user u)
                   (stored-hash (assq-ref user 'password))
                   (stored-salt (assq-ref user 'salt))
                   (password-ok? (verify-password password
                                                  #:hash stored-hash
                                                  #:salt stored-salt)))
              (if (not password-ok?)
                (redirect-to rc
                             (string->uri (format #f
                                                  "~a/login?login_failed=true~a"
                                                  (current-myhost)
                                                  (notice-query #:title (G_
                                                                         "could not sign you in")
                                                                #:body (G_
                                                                        "that email and password do not match an account")
                                                                #:duration-millis
                                                                8000)))
                             #:status 302)
                (let* ((user-identifier (assq-ref user 'identifier))
                       ;; The permissions column decides what this session
                       ;; may do, so it is read as data -- never evaluated.
                       (permissions (permissions-from-column (assq-ref user
                                                               'permissions)))
                       ;; A password still stored the old way proves the
                       ;; user knows it, which is the moment to replace it
                       ;; with one derived by a KDF.  Nobody is asked to
                       ;; change anything, and nothing is lost.
                       (_ (when (password-hash-legacy? stored-hash)
                            (sql-execute! rc
                                          (sql-update 'users
                                                      `((password unquote
                                                                  (hash-password
                                                                   password))
                                                        (salt . ""))
                                                      #:where `((identifier
                                                                 unquote
                                                                 user-identifier)))
                                          #:name "upgrade-password-hash")))
                       (get-owner-details (lambda ()
                                            `((id unquote user-identifier)
                                              (email unquote
                                                     (assq-ref user
                                                               'email))
                                              (name unquote
                                                    (assq-ref user
                                                              'username))
                                              (permissions unquote
                                                           permissions))))
                       (t (generate-token #:encryption-key encryption-key
                                          #:signing-key signing-key
                                          #:token-validity-seconds
                                          session-token-validity-seconds
                                          #:get-owner-details
                                          get-owner-details)))
                  (remember-cookie! rc session-cookie-name t
                                    #:expires
                                    session-token-validity-seconds)
                  (redirect-to rc
                               (string->uri (format #f
                                                    "~a/songs?login_succeeded=true~a"
                                                    (current-myhost)
                                                    (notice-query #:title (G_
                                                                           "signed in")
                                                                  #:body (G_
                                                                          "welcome back; you may now add and edit songs"))))
                               #:status 302))))))))

(get "/logout"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (begin
         (forget-cookie! rc session-cookie-name)

         (redirect-to rc
                      (string->uri (format #f "~a/"
                                           (current-myhost)))
                      #:status 302))))
