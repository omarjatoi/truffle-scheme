;; A (chibi) shim for the SRFI tests (tests/srfi/, design.md D21 "How the tests run").
;;
;; chibi-scheme's (chibi) is its core environment, which chibi's own SRFI tests
;; (lib/srfi/<N>/test.sld, vendored as tests/srfi/<N>/test.sld) import beside
;; (chibi test). This one is every R7RS-small standard library's bindings, which
;; is what those tests use of it so far, with the few of chibi's own procedures
;; below. A test that needs one of chibi's own extensions gets it added here, in
;; portable R7RS, by the task that vendors it.

(define-library (chibi)
  (import (scheme base) (scheme case-lambda) (scheme char) (scheme complex) (scheme cxr)
          (scheme eval) (scheme file) (scheme inexact) (scheme lazy) (scheme load)
          (scheme process-context) (scheme read) (scheme repl) (scheme time) (scheme write)
          (only (scheme r5rs) exact->inexact inexact->exact))
  (export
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
          display write write-shared write-simple
          ;; chibi's R5RS names, which SRFI 1's test uses.
          exact->inexact inexact->exact
          ;; chibi's exceptions, as far as SRFI 69's test makes one and reads its kind.
          make-exception exception-kind
          ;; chibi's string ports, which SRFI 38's test uses.
          call-with-input-string call-with-output-string)
  (begin
    (define-record-type exception
      (make-exception kind message irritants procedure source)
      exception?
      (kind exception-kind)
      (message exception-message)
      (irritants exception-irritants)
      (procedure exception-procedure)
      (source exception-source))
    (define (call-with-input-string string proc)
      (proc (open-input-string string)))
    (define (call-with-output-string proc)
      (let ((port (open-output-string)))
        (proc port)
        (get-output-string port)))))
