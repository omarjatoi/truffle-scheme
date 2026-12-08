;; SRFI 132's own test, tests/srfi/132/sorting/srfi-132-test.sps, run unedited (tests/srfi/README.md).
;; It is a Larceny program: two define-library forms, (local olin), which includes the vendored
;; files of the sample for Olin Shivers's own sorts, and (local benchmarking), then the program's
;; import and body. That is no R7RS program, so this loads it into the interaction environment,
;; where define-library and import are forms like the others, as Larceny's top level takes them.
;;
;; - The test imports random-integer from (srfi 27), only to fill its random vectors. Until (srfi
;;   27) is a library (plan.md M15-35), this declares a stand-in first: a linear congruential
;;   generator, which serves the test as well. With (srfi 27), the real one runs.
;; - The test imports (scheme base) without its vector-copy, which Olin's code then calls, but
;;   never defines it: the interaction environment's is R7RS's, which does what that code means.
;; - A failing check prints "Error: test failed: <name>" and goes on, and the program ends
;;   normally either way, so this captures the output, prints it, and fails if a check did.
(import (scheme base) (scheme eval) (scheme load) (scheme process-context) (scheme repl)
        (scheme write))

(define env (interaction-environment))

(cond-expand
 ((library (srfi 27)))
 (else
  (eval '(define-library (srfi 27)
           (export random-integer)
           (import (scheme base))
           (begin
             (define state 4242)
             (define (random-integer n)
               (set! state (modulo (+ (* state 1103515245) 12345) 2147483648))
               (quotient (* state n) 2147483648))))
        env)))

(define output (open-output-string))
(parameterize ((current-output-port output))
  (load "sorting/srfi-132-test.sps" env))
(define text (get-output-string output))
(write-string text)

(define (contains? text part)
  (let ((n (string-length text)) (m (string-length part)))
    (let loop ((i 0))
      (and (<= (+ i m) n)
           (or (string=? (substring text i (+ i m)) part)
               (loop (+ i 1)))))))

(exit (not (contains? text "Error: test failed")))
