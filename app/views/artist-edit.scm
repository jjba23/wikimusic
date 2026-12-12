;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (app views artist-edit)
  #:use-module (wikimusic html)
  #:use-module (wikimusic domain)
  #:use-module (artanis artanis)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (artanis i18n locale)
  #:use-module (ice-9 i18n)
  #:use-module (kracht prelude)
  #:use-module (web uri)
  #:use-module (hygguile hygguile)
  #:use-module (ice-9 textual-ports)
  #:use-module (ice-9 string-fun)
  #:export (artist-edit-page artist-new-page artist-form))

(define* (artist-edit-page G_
                           #:key artist
                           (artworks '())
                           (external-sources '())
                           ;; Whether the session may write to this page: its
                           ;; maker, or a super account, while the session also
                           ;; holds the grant the route asks for.
                           (owner? #f)
                           ;; The artworks whose edit form this session may
                           ;; use, decided one row at a time.
                           (editable-artworks '())
                           ;; Whether the session holds the delete grant and
                           ;; owns the page.
                           (can-delete? #f)
                           is-logged-in)
  (let* ((artwork-forms (map (lambda (a)
                               `(div (figure (@ (class ,(mk-class '(py-3
                                                                    sm:w-32))))
                                             (img (@ (loading lazy)
                                                     (class ,(mk-class '(rounded-xl)))
                                                     (src ,(uri-decode (assq-ref
                                                                        a
                                                                        'content-url))))))
                                     ,(if (member (assq-ref a 'identifier)
                                                  editable-artworks)
                                          (artwork-form G_
                                                        #:entity 'artist
                                                        #:entity-identifier (assq-ref
                                                                             artist
                                                                             'identifier)
                                                        #:artwork-identifier (assq-ref
                                                                              a
                                                                              'identifier)
                                                        #:content-url (uri-decode (assq-ref
                                                                                   a
                                                                                   'content-url))
                                                        #:content-caption (assoc-ref-or-empty-str
                                                                           a
                                                                           'content-caption)
                                                        #:order-value (assq-ref a
                                                                                'order-value))
                                          '())))
                             artworks))
         (body `(div (@ (class ,(mk-class '(px-2 py-4))))
                     (div (@ (class ,(mk-class '(py-3))))
                          ,(if (assq-ref artist
                                         'identifier)
                             (wm-page-heading "dark:text-stone-300 font-light font-sans hg-leading-display text-3xl text-onyx-300" (format #f "~a: ~a"
                                                                                                                                           (G_ "editing artist")
                                                                                                                                           (assq-ref artist
                                                                                                                                                     'display-name)))
                             (wm-page-heading "dark:text-stone-300 font-light font-sans hg-leading-display text-3xl text-onyx-300" (G_ "new artist"))))
                     ,@(if (assq-ref artist 'identifier)
                         `((p (a (@ (href ,(format #f
                                                   "/artists/uuid/~a/history"
                                                   (assq-ref artist
                                                              'identifier)))
                                     (class "wm-button-quiet"))
                                ,(G_ "history"))))
                         '())
                     (details (summary (@ (class ,(mk-class '(font-black
                                                              text-onyx-300
                                                              dark:text-stone-300
                                                              text-md
                                                              cursor-pointer))))
                                       ,(G_ "edit artworks"))
                              ,artwork-forms)
                     ,@(owner-section G_ owner? (G_ "editing artist")
                                      #:open? #t
                                      #:body (artist-form G_
                                                          #:identifier (assq-ref
                                                                       artist
                                                                       'identifier)
                                                          #:display-name (assq-ref
                                                                         artist
                                                                         'display-name)
                                                          #:description
                                                          (assoc-ref-or-empty-str
                                                           artist
                                                           'description)))
                     ,@(owner-section G_ owner? (G_ "new artwork")
                                      #:body (artwork-form G_
                                                           #:entity 'artist
                                                           #:entity-identifier
                                                           (assq-ref artist
                                                                     'identifier)))
                     ,@(owner-section G_ owner? (G_ "editing external sources")
                                      #:body (external-sources-form G_
                                                                    #:entity 'artist
                                                                    #:entity-identifier
                                                                    (assq-ref
                                                                     artist
                                                                     'identifier)
                                                                    #:external-sources-identifier
                                                                    (assq-ref
                                                                     external-sources
                                                                     'identifier)
                                                                    #:wikipedia-url
                                                                    (uri-decode
                                                                     (assoc-ref-or-empty-str
                                                                      external-sources
                                                                      'wikipedia-url))
                                                                    #:spotify-url
                                                                    (uri-decode
                                                                     (assoc-ref-or-empty-str
                                                                      external-sources
                                                                      'spotify-url))
                                                                    #:youtube-url
                                                                    (uri-decode
                                                                     (assoc-ref-or-empty-str
                                                                      external-sources
                                                                      'youtube-url))
                                                                    #:soundcloud-url
                                                                    (uri-decode
                                                                     (assoc-ref-or-empty-str
                                                                      external-sources
                                                                      'soundcloud-url))))
                     ,@(owner-section
                        G_ (and can-delete? (assq-ref artist 'identifier) #t)
                        (G_ "delete this page")
                        #:body (delete-entity-form
                                G_
                                #:entity 'artist
                                #:entity-identifier (assq-ref artist
                                                             'identifier)
                                #:confirmation
                                (G_
                                 "delete this artist and everything on it?"))))))
    (html-template G_
                   #:is-logged-in is-logged-in
                   #:title "Edit an artist · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:body body)))

(define* (artist-new-page G_
                          #:key is-logged-in)
  (html-template G_
                 #:title "New artist · WikiMusic"
                 #:robots "noindex, nofollow"
                 #:is-logged-in is-logged-in
                 #:body `(div (@ (class ""))
                              ,(artist-form G_))))

(define* (artist-form G_
                      #:key (identifier #f)
                      (display-name "")
                      (description ""))
  `((form (@ (method POST)
             (action ,(if identifier
                        (format #f "/artists/uuid/~a/edit" identifier)
                        "/artists/new"))
             (content-type application/x-www-form-urlencoded))
          (div ,(input #:label (G_ "display name")
                       #:name "display-name"
                       #:value display-name
                       #:required #t)
               ,(textarea #:label (G_ "description")
                          #:name "description"
                          ;; The column is rendered as Org by `org2html' when
                          ;; the page is read, so the one who writes it is told
                          ;; so here rather than left to find out.
                          #:help-text (G_
                                       "descriptions are written in Org mode syntax")
                          #:value description))
          (div ,(submit-button (if identifier
                                 (G_ "edit")
                                 (G_ "create")))))))

