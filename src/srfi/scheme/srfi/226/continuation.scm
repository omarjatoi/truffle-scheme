;; As %continue (control.scm) applies a continuation to values, but proc is called with objs in it.
(define (%call-in-continuation k proc objs)
  (unless (procedure? proc)
    (error "call-in-continuation: argument 2 is not a procedure" proc))
  (let ((k (%continuation-here k)))
    (%rewind (%current-dynamic-env) (%continuation-dynamic-env k))
    (%call-in k proc objs)))

(define (call-in-continuation cont proc . objs)
  (%call-in-continuation (%continuation-of cont 'call-in-continuation) proc objs))

(define (%non-composable cont who)
  (unless (non-composable-continuation? cont)
    (error (string-append who ": argument 1 is not a non-composable continuation") cont))
  cont)

(define (call-in cont proc . objs)
  (%call-in-continuation (%continuation-of (%non-composable cont "call-in") 'call-in) proc objs))

(define (return-to cont . objs)
  (%call-in-continuation (%continuation-of (%non-composable cont "return-to") 'return-to) values objs))

;; "Installs an otherwise inaccessible continuation prompt": its tag is new, and says it's a barrier's.
(define (call-with-continuation-barrier thunk)
  (call-with-continuation-prompt thunk (%barrier-tag)))

;; The SRFI's definition.
(define-syntax unwind-protect
  (syntax-rules ()
    ((unwind-protect protected-expr cleanup-expr ...)
     (dynamic-wind
       (lambda () (values))
       (lambda () (call-with-continuation-barrier (lambda () protected-expr)))
       (lambda () (values) cleanup-expr ...)))))
