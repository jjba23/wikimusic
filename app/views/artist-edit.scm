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
                           ;; Whether the session may add a row to this
                           ;; artist's page: its maker, or a super account.
                           (owner? #f)
                           is-logged-in)
  (let* ((artwork-forms (map (lambda (a)
                               `(div (figure (@ (class ,(mk-class '(py-3
                                                                    sm:w-32))))
                                             (img (@ (loading lazy)
                                                     (class ,(mk-class '(rounded-xl)))
                                                     (src ,(uri-decode (assq-ref
                                                                        a
                                                                        'content-url))))))
                                     ,(artwork-form G_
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
                                                                            'order-value))))
                             artworks))
         ;; The forms that add a row to this page are offered only to the
         ;; session that may use them: the page's maker, or a super account.
         ;; The routes refuse anyone else (see `guard-owner').
         (owner-sections
          (if owner?
              `(,(hr)
                (details (summary (@ (class ,(mk-class '(font-black
                                                          text-onyx-300
                                                          dark:text-stone-300
                                                          text-md
                                                          cursor-pointer)))))
                         ,(G_ "new artwork")
                         ,(artwork-form G_
                                        #:entity 'artist
                                        #:entity-identifier (assq-ref
                                                             artist
                                                             'identifier)))
                ,(hr)
                (details (summary (@ (class ,(mk-class '(font-black
                                                          text-onyx-300
                                                          dark:text-stone-300
                                                          text-md
                                                          cursor-pointer)))))
                         ,(G_ "editing external sources")
                         ,(external-sources-form G_
                                                 #:entity 'artist
                                                 #:entity-identifier (assq-ref
                                                                      artist
                                                                      'identifier)
                                                 #:external-sources-identifier
                                                 (assq-ref external-sources
                                                           'identifier)
                                                 #:wikipedia-url (uri-decode
                                                                  (assoc-ref-or-empty-str
                                                                   external-sources
                                                                   'wikipedia-url))
                                                 #:spotify-url (uri-decode
                                                                (assoc-ref-or-empty-str
                                                                 external-sources
                                                                 'spotify-url))
                                                 #:youtube-url (uri-decode
                                                                (assoc-ref-or-empty-str
                                                                 external-sources
                                                                 'youtube-url))
                                                 #:soundcloud-url (uri-decode
                                                                   (assoc-ref-or-empty-str
                                                                    external-sources
                                                                    'soundcloud-url)))))
              '()))
         (body `(div (@ (class ,(mk-class '(px-2 py-4))))
                     (div (@ (class ,(mk-class '(py-3))))
                          ,(if (assq-ref artist
                                         'identifier)
                             (wm-page-heading "dark:text-stone-300 font-light font-sans hg-leading-display text-3xl text-onyx-300" (format #f "~a: ~a"
                                                                                                                                           (G_ "editing artist")
                                                                                                                                           (assq-ref artist
                                                                                                                                                     'display-name)))
                             (wm-page-heading "dark:text-stone-300 font-light font-sans hg-leading-display text-3xl text-onyx-300" (G_ "new artist"))))
                     (details (summary (@ (class ,(mk-class '(font-black
                                                              text-onyx-300
                                                              dark:text-stone-300
                                                              text-md
                                                              cursor-pointer))))
                                       ,(G_ "edit artworks"))
                              ,artwork-forms)
                     ,(hr)
                     (details (@ (open true))
                              (summary (@ (class ,(mk-class '(font-black
                                                              text-onyx-300
                                                              dark:text-stone-300
                                                              text-md
                                                              cursor-pointer))))
                                       ,(G_ "editing artist"))
                              ,(artist-form G_
                                            #:identifier (assq-ref artist
                                                                   'identifier)
                                            #:display-name (assq-ref artist
                                                                     'display-name)
                                            #:description (assoc-ref-or-empty-str
                                                           artist
                                                           'description)))
                     ,@owner-sections)))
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

