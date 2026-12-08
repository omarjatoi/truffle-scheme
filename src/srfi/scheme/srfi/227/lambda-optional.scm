;; © 2021 Marc Nieper-Wißkirchen, Daphne Preston-Kendal.
;;
;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation files
;; (the "Software"), to deal in the Software without restriction,
;; including without limitation the rights to use, copy, modify, merge,
;; publish, distribute, sublicense, and/or sell copies of the Software,
;; and to permit persons to whom the Software is furnished to do so,
;; subject to the following conditions:
;;
;; The above copyright notice and this permission notice (including the
;; next paragraph) shall be included in all copies or substantial
;; portions of the Software.
;;
;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT.  IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS
;; BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
;; ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
;; CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
;; SOFTWARE.

;;; truffle-scheme (design.md D21): the R7RS sample implementation in the SRFI 227 repository,
;;; lib/srfi/lambda-optional.scm (commit 3c1ad26f447b), by Daphne Preston-Kendal; the file has no
;;; notice of its own, so the SRFI document's, which covers the repository, is above. Included by
;;; srfi.227.sld. Unchanged: opt-lambda (lambda-optional) and opt*-lambda (lambda-optional*)
;;; expand to a case-lambda with a clause per number of optional arguments given, each a call of
;;; the procedure itself with the missing ones' inits, and a last clause whose body is the
;;; procedure's, in tail position. define-optional and define-optional* are the sample's, which
;;; its library doesn't export; srfi.227.definition.sld defines the SRFI's define-optionals and
;;; define-optionals* instead.

(define-syntax lambda-optional
  (syntax-rules ()
    ((_ (req-name ... (opt-name opt-default) . rest) . body)
     (%lambda-optional-parse (req-name ...)
                             ((opt-name opt-default optarg))
                             rest
                             . body))
    ((_ formals . body)
     (lambda formals . body))))

(define-syntax %lambda-optional-parse
  (syntax-rules ()
    ;; workaround for the greediness of ellipsis
    ((_ (req-name ... (opt-name opt-default) . more)
        ((n d a) ...) rest
        . body)
     (%lambda-optional-parse (req-name ...)
                             ((opt-name opt-default optarg)
                              (n d a) ...
                              . more)
                             rest
                             . body))
    ;;; all optional args gathered
    ((_ (req-name ...) ((opt-name opt-default optarg) ...) rest . body)
     (%lambda-optional-generate-temporaries
      (req-name ...)
      (req-name ...)
      ()
      ((opt-name opt-default optarg) ...)
      rest . body))))

(define-syntax %lambda-optional-generate-temporaries
  (syntax-rules ()
    ((_ (req-name ...)
        (name-w/o-gensym . more-names-w/o-gensyms)
        gensyms
        opts rest . body)
     (%lambda-optional-generate-temporaries
      (req-name ...)
      more-names-w/o-gensyms
      (reqarg . gensyms)
      opts rest . body))
    ((_ (req-name ...)
        ()
        (req-gensym ...)
        ((opt-name opt-default opt-gensym) ...)
        rest . body)
     (%lambda-optional-case-lambda
      () (req-name ...) (req-gensym ...)
      (opt-name ...)
      (opt-default ...)
      (opt-gensym ...)
      rest . body))))

(define-syntax %lambda-optional-case-lambda
  (syntax-rules ()
    ((_ (clause ...) (req-name ...) (req-gensym ...)
        (opt-name . more-opt-names)
        (default . more-defaults)
        (opt-gensym . more-opt-gensyms)
        rest . body)
     (%lambda-optional-case-lambda
      (clause ...
       ((req-gensym ...)
        (req-gensym ...
         default
         . more-defaults)))
      (req-name ... opt-name)
      (req-gensym ... opt-gensym)
      more-opt-names more-defaults more-opt-gensyms
      rest . body))
    ((_ (((clause-formals ...) (clause-reals ...)) ...)
        (req-name ...) gensyms () () () rest  . body)
     (letrec ((f (case-lambda ((clause-formals ...) (f clause-reals ...)) ...
                              ((req-name ... . rest) . body))))
       f))))

(define-syntax define-optional
  (syntax-rules ()
    ((_ (name . formals) . body)
     (define name (lambda-optional formals . body)))))

(define-syntax lambda-optional*
  (syntax-rules ()
    ((_ (req-name ... (opt-name opt-default) . rest) . body)
     (%lambda-optional*-parse (req-name ...)
                              ((opt-name opt-default))
                              rest
                              . body))
    ((_ formals . body)
     (lambda formals . body))))

(define-syntax %lambda-optional*-parse
  (syntax-rules ()
    ((_ (req-name ... (opt-name opt-default) . more)
        ((n d) ...) rest
        . body)
     (%lambda-optional*-parse (req-name ...)
                             ((opt-name opt-default)
                              (n d) ...
                              . more)
                             rest
                             . body))
    ;;; all optional args gathered
    ((_ (req-name ...) ((opt-name opt-default) ...) rest . body)
     (%lambda-optional*-case-lambda
      ()
      (req-name ...)
      ((opt-name opt-default) ...)
      rest . body))))

(define-syntax %lambda-optional*-case-lambda
  (syntax-rules ()
    ((_ (clause ...) (req-name ...)
        ((opt-name opt-default) . more-opts)
        rest . body)
     (%lambda-optional*-case-lambda
      (clause ...
       ((req-name ...) (req-name ... opt-default)))
      (req-name ... opt-name)
      more-opts rest . body))
    ((_ (((clause-formals ...) (clause-reals ...)) ...) (req-name ...)
        ()
        rest . body)
     (letrec ((f (case-lambda ((clause-formals ...) (f clause-reals ...)) ...
                              ((req-name ... . rest) . body))))
       f))))

(define-syntax define-optional*
  (syntax-rules ()
    ((_ (name . formals) . body)
     (define name (lambda-optional* formals . body)))))
