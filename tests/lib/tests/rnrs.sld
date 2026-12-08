;; An (rnrs) shim for the SRFI tests that are R6RS programs (tests/srfi/, design.md D21 "How
;; the tests run"): tests/srfi-ours/drivers/r6rs-program.scm rewrites such a program's
;; (rnrs ...) imports to this library.
;;
;; It is every R7RS-small standard library's bindings, which R6RS's mostly share, and the R6RS
;; forms the tests use that R7RS lacks: so far `assert`; and, for SRFI 128's test, `&condition`,
;; `condition-predicate` and `record-type-descriptor`, as far as a test of a raised condition goes. A test that needs more of R6RS gets it
;; added here, in portable R7RS, by the task that vendors it.

(define-library (tests rnrs)
  (import (scheme base) (scheme case-lambda) (scheme char) (scheme complex) (scheme cxr)
          (scheme eval) (scheme file) (scheme inexact) (scheme lazy) (scheme load)
          (scheme process-context) (scheme read) (scheme repl) (scheme time) (scheme write))
  (export
          assert &condition condition-predicate record-type-descriptor
          * + - ... / < <= = => > >= _ abs and append apply assoc assq assv begin
          binary-port? boolean=? boolean? bytevector bytevector-append bytevector-copy
          bytevector-copy! bytevector-length bytevector-u8-ref bytevector-u8-set!
          bytevector? caar cadr call-with-current-continuation call-with-port
          call-with-values call/cc car case cdar cddr cdr ceiling char->integer
          char-ready? char<=? char<? char=? char>=? char>? char? close-input-port
          close-output-port close-port complex? cond cond-expand cons current-error-port
          current-input-port current-output-port define define-record-type define-syntax
          define-values denominator do dynamic-wind else eof-object eof-object? eq?
          equal? eqv? error error-object-irritants error-object-message error-object?
          even? exact exact-integer-sqrt exact-integer? exact? expt features file-error?
          floor floor-quotient floor-remainder floor/ flush-output-port for-each gcd
          get-output-bytevector get-output-string guard if import include include-ci
          inexact inexact? input-port-open? input-port? integer->char integer? lambda
          lcm length let let* let*-values let-syntax let-values letrec letrec*
          letrec-syntax list list->string list->vector list-copy list-ref list-set!
          list-tail list? make-bytevector make-list make-parameter make-string
          make-vector map max member memq memv min modulo negative? newline not null?
          number->string number? numerator odd? open-input-bytevector open-input-string
          open-output-bytevector open-output-string or output-port-open? output-port?
          pair? parameterize peek-char peek-u8 port? positive? procedure? quasiquote
          quote quotient raise raise-continuable rational? rationalize read-bytevector
          read-bytevector! read-char read-error? read-line read-string read-u8 real?
          remainder reverse round set! set-car! set-cdr! square string string->list
          string->number string->symbol string->utf8 string->vector string-append
          string-copy string-copy! string-fill! string-for-each string-length string-map
          string-ref string-set! string<=? string<? string=? string>=? string>? string?
          substring symbol->string symbol=? symbol? syntax-error syntax-rules
          textual-port? truncate truncate-quotient truncate-remainder truncate/
          u8-ready? unless unquote unquote-splicing utf8->string values vector
          vector->list vector->string vector-append vector-copy vector-copy!
          vector-fill! vector-for-each vector-length vector-map vector-ref vector-set!
          vector? when with-exception-handler write-bytevector write-char write-string
          write-u8 zero? case-lambda char-alphabetic? char-ci<=? char-ci<? char-ci=?
          char-ci>=? char-ci>? char-downcase char-foldcase char-lower-case?
          char-numeric? char-upcase char-upper-case? char-whitespace? digit-value
          string-ci<=? string-ci<? string-ci=? string-ci>=? string-ci>? string-downcase
          string-foldcase string-upcase angle imag-part magnitude make-polar
          make-rectangular real-part caaar caadr cadar caddr cdaar cdadr cddar cdddr
          caaaar caaadr caadar caaddr cadaar cadadr caddar cadddr cdaaar cdaadr cdadar
          cdaddr cddaar cddadr cdddar cddddr environment eval call-with-input-file
          call-with-output-file delete-file file-exists? open-binary-input-file
          open-binary-output-file open-input-file open-output-file with-input-from-file
          with-output-to-file acos asin atan cos exp finite? infinite? log nan? sin sqrt
          tan delay delay-force force make-promise promise? load command-line
          emergency-exit exit get-environment-variable get-environment-variables read
          interaction-environment current-jiffy current-second jiffies-per-second
          display write write-shared write-simple)
  (begin
    ;; R6RS §11.14: the value of expression if it is true, else an assertion violation.
    (define-syntax assert
      (syntax-rules ()
        ((_ expression)
         (let ((value expression))
           (if value value (error "assertion failed" 'expression))))))

    ;; R6RS libraries §7.2: the condition type all conditions are of, which is what R7RS's error
    ;; objects are taken for.
    (define &condition (list '&condition))

    ;; R6RS libraries §6.2: a record type's descriptor, here only &condition's, which is itself.
    (define-syntax record-type-descriptor
      (syntax-rules ()
        ((_ name) name)))

    ;; R6RS libraries §7.2: the predicate of a condition type's conditions.
    (define (condition-predicate type)
      (if (eq? type &condition)
          error-object?
          (error "condition-predicate: not a condition type the shim has" type)))))
