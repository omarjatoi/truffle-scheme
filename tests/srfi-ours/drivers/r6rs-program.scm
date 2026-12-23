;; The driver of an r6rs-program (tests/srfi-ours/README.md, design.md D21 "How the tests run"):
;; a vendored R6RS top-level program, run without editing it.
;;
;;   r6rs-program.scm FILE
;;
;; It reads FILE as data, brackets and #!r6rs included ((tests parts)'s read-r6rs-forms); rewrites
;; the import form's library names, (rnrs ...) to tests/lib's (tests rnrs), without R6RS's version
;; references, and a SRFI library's R6RS name to its R7RS one where the SRFI gives both; and
;; evaluates the program's body as one body (R6RS §8.1: a top-level program's body is a lambda
;; body, whose definitions and expressions may mix, design.md D14) in the environment of those
;; import sets. An error, a failing assert among them, ends the program with it, which the runner
;; counts as the file's one test failing.
(import (scheme base) (scheme eval) (scheme process-context) (tests parts))

;; An R6RS import set as R7RS's environment takes it.
(define (import-set set)
  (cond ((and (pair? set) (memq (car set) '(only except prefix rename)) (pair? (cdr set)) (pair? (cadr set)))
         (cons (car set) (cons (import-set (cadr set)) (cddr set))))
        ((and (pair? set) (eq? (car set) 'for) (pair? (cdr set)))
         (import-set (cadr set)))
        ((and (pair? set) (eq? (car set) 'library) (pair? (cdr set)))
         (library-name (cadr set)))
        (else (library-name set))))

;; Without a version reference (a list, last), (rnrs ...) as (tests rnrs), and a SRFI library
;; as R7RS names it.
(define (library-name name)
  (let ((name (if (pair? (list-ref name (- (length name) 1)))
                  (reverse (cdr (reverse name)))
                  name)))
    (cond ((eq? (car name) 'rnrs) '(tests rnrs))
          ((assoc name r6rs-srfi-names) => cdr)
          (else name))))

;; The SRFI libraries whose R6RS name is not (srfi :N ...)'s rewrite to (srfi N ...) (the name
;; table, design.md D21), each with the R7RS name the SRFI gives it: SRFI 227's definitions
;; ("exported by the (srfi :227 opt-lambda definitions) sublibrary (for R6RS systems) and by the
;; (srfi 227 definition) sublibrary (for R7RS systems)").
(define r6rs-srfi-names
  '(((srfi :227 opt-lambda definitions) . (srfi 227 definition))))

(let* ((forms (read-r6rs-forms (cadr (command-line))))
       (imports (car forms)))
  (unless (and (pair? imports) (eq? (car imports) 'import))
    (error "not an R6RS top-level program: its first form is no import" imports))
  (eval `(%driver-let () ,@(cdr forms) #t)
        (apply environment
               '(rename (only (scheme base) let) (let %driver-let))
               (map import-set (cdr imports)))))
