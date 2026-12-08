;; SRFI 39, Parameter objects (plan.md M15-05): make-parameter and parameterize, which (srfi 39)
;; exports, from the SRFI's examples, imported beside (scheme base), whose bindings it re-exports.
;; SRFI 39's parameter objects also take one argument, which sets the innermost binding to the
;; converter's result; R7RS's take none, and ours take one as SRFI 39's do (design.md D8).
(import (scheme base) (scheme write) (srfi 39) (prefix (srfi parameters) s39:) (chibi test))

(test-begin "srfi-39")

;; with-output-to-string isn't R7RS's: the examples' prompt uses it.
(define (with-output-to-string thunk)
  (let ((out (open-output-string)))
    (parameterize ((current-output-port out)) (thunk))
    (get-output-string out)))

;; The SRFI's examples.
(define radix
  (make-parameter 10))

(define write-shared
  (make-parameter
   #f
   (lambda (x)
     (if (boolean? x)
         x
         (error "only booleans are accepted by write-shared")))))

(test 10 (radix))
(radix 2)
(test 2 (radix))
(test-error (write-shared 0))

(define prompt
  (make-parameter
   123
   (lambda (x)
     (if (string? x)
         x
         (with-output-to-string (lambda () (write x)))))))

(test "123" (prompt))
(prompt ">")
(test ">" (prompt))

(test 2 (radix))
(test 16 (parameterize ((radix 16)) (radix)))
(test 2 (radix))

(define (f n) (number->string n (radix)))

(test "1010" (f 10))
(test "12" (parameterize ((radix 8)) (f 10)))
(test "1010" (parameterize ((radix 8) (prompt (f 10))) (prompt)))

;; Setting a parameterized parameter sets the innermost binding, through the converter.
(test '("5" "123" ">")
      (let ((inner (parameterize ((prompt 1)) (prompt 5) (prompt))))
        (list inner (parameterize ((prompt 123)) (prompt)) (prompt))))
(test #t (eq? make-parameter s39:make-parameter))

(test-end)
