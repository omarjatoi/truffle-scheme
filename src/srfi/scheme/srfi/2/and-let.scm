;; The following implementations of and-let* were contributed by Marc
;; Nieper-Wißkirchen.  He said, "I think you can consider the code being
;; in the public domain."

;;; truffle-scheme (design.md D21): the portable syntax-rules version of and-let* in the SRFI 2
;;; repository's contrib/README.org (commit 202c7ecd95a6), whose note is above; included by
;;; srfi.2.sld. What changed:
;;; - (and-let* () body ...) is (let () body ...), not (begin body ...): BODY "is a body as in a
;;;   LET* form" (the SRFI's 2020-10-26 erratum), so it may start with definitions.
;;; - A claw that is not a list must be a variable (BOUND-VARIABLE in the SRFI's grammar), and
;;;   so must the first of a (VARIABLE EXPRESSION) claw: anything else is a syntax error, by
;;;   %and-let*-if-variable, where the README's version takes it as an expression. That is the
;;;   README's own suggestion ("If you want to signal invalid uses, you can do this with a bit
;;;   more effort by using a helper macro ... that portably checks whether a macro argument is an
;;;   identifier"), and the check of its syntax-case version.
;;; As upstream, the last claw's expression, or the body's last expression, is in tail position.

(define-syntax and-let*
  (syntax-rules ()
    ((_ ())
     #t)
    ((_ () form form* ...)
     (let () form form* ...))
    ((_ ((id expr)))
     (%and-let*-if-variable id expr (syntax-error "and-let*: not a variable" id)))
    ((_ ((expr)))
     expr)
    ((_ (id))
     (%and-let*-if-variable id id (syntax-error "and-let*: invalid claw" id)))
    ((_ ((id expr) . claw*) . body)
     (let ((id expr))
       (and id (and-let* claw* . body))))
    ((_ ((expr) . claw*) . body)
     (and expr (and-let* claw* . body)))
    ((_ (id . claw*) . body)
     (%and-let*-if-variable id
                            (and id (and-let* claw* . body))
                            (syntax-error "and-let*: invalid claw" id)))
    ((_ . _)
     (syntax-error "and-let*: ill-formed and-let* form"))))

;; (%and-let*-if-variable x sk fk) is sk if x is an identifier, else fk. An identifier in a
;; pattern is a pattern variable, which matches anything; any other datum matches only itself.
(define-syntax %and-let*-if-variable
  (syntax-rules ()
    ((_ (x . y) sk fk) fk)
    ((_ #(x ...) sk fk) fk)
    ((_ x sk fk)
     (let-syntax ((test (syntax-rules ()
                          ((_ x t f) t)
                          ((_ y t f) f))))
       (test %and-let*-not-a-datum sk fk)))))
