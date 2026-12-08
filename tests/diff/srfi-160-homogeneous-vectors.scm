;; SRFI 160, Homogeneous numeric vector libraries: each type's procedures on the SRFI's examples
;; and more, written as chibi-scheme writes them (#s16(1 2 3)), compared with chibi (design.md D21,
;; "Homogeneous numeric vectors"). Left out, where chibi departs from SRFI 160 or from R7RS's "it
;; is an error" as we take it (design.md D19; tests/srfi-ours/160 tests ours):
;; - an exact number stored into a float or complex vector, which chibi converts (1 to 1.0) and
;;   SRFI 160 makes an error;
;; - @vector-every on an empty vector, which chibi 0.12 fails on (an assertion of uvector-ref) and
;;   SRFI 160 says is #t;
;; - @vector-take-while, -take-while-right, -drop-while and -drop-while-right, whose arguments
;;   chibi 0.12 takes in the other order (vec pred, where SRFI 160 has pred vec);
;; - a u8vector's printed form, where chibi writes some elements in hex (#u8(0 #xFF)), and
;;   a flonum's exponent, which chibi writes as 1e+300;
;; - @vector-index and -index-right on more than one vector, which chibi 0.12 doesn't take;
;; - @vector-unfold!, @vector-unfold-right! and @vector-comparator, which chibi 0.12 hasn't;
;; - errors, whose messages differ;
;; - chibi's own types, u1, f8 and f16, which SRFI 160 hasn't.
(import (scheme base) (scheme write)
        (srfi 160 base) (srfi 160 u8) (srfi 160 s8) (srfi 160 u16) (srfi 160 s16) (srfi 160 u32)
        (srfi 160 s32) (srfi 160 u64) (srfi 160 s64) (srfi 160 f32) (srfi 160 f64) (srfi 160 c64)
        (srfi 160 c128))

(define (show . xs)
  (for-each (lambda (x) (write x) (display " ")) xs)
  (newline))

;; The printed form of each type, its ranges' ends, and its procedures of (srfi 160 base).
(show (u8vector->list (u8vector 0 255)) (s8vector -128 127) (u16vector 0 65535) (s16vector -32768 32767))
(show (u32vector 0 4294967295) (s32vector -2147483648 2147483647))
(show (u64vector 0 9223372036854775808 18446744073709551615) (s64vector -9223372036854775808 9223372036854775807))
(show (f32vector 1.5 0.1 1e40 -0.0) (f64vector 1.5 0.1 12345.5 -0.0))
(show (c64vector 1.5 0.1-2.0i) (c128vector 1.5 0.1-2.0i))
(show (make-s16vector 3 7) (make-f64vector 2 2.5) (make-c128vector 1 1.0+1.0i) (u8vector->list (make-u8vector 2 9)))
(show (s16vector) (f32vector) (c64vector))
(show (list->u32vector '(1 2 3)) (u32vector->list (u32vector 1 2 3)) (u32vector->list (u32vector 1 2 3) 1)
      (u32vector->list (u32vector 1 2 3) 1 2))
(show (s8vector-length (s8vector 1 2 3)) (s8vector-ref (s8vector 1 -2 3) 1) (c64vector-ref (c64vector 1.0+2.0i) 0))
(let ((v (u16vector 1 2 3)))
  (u16vector-set! v 0 65535)
  (show v))
(show (s16vector? (s16vector)) (s16vector? (u16vector)) (s16vector? (vector)) (u8vector? (bytevector 1))
      (vector? (f64vector)) (bytevector? (s8vector)))
(show (u8? 255) (u8? 256) (s8? -128) (s8? -129) (u16? 65535) (s16? 32768) (u32? 4294967295) (s32? -2147483649)
      (u64? 18446744073709551615) (u64? -1) (s64? 9223372036854775807) (f32? 1.5) (f32? 1) (f64? 1.5)
      (c64? 1.0+2.0i) (c64? 1.5) (c128? 1))

;; equal? and eqv?.
(show (equal? (s16vector 1 2) (s16vector 1 2)) (equal? (s16vector 1 2) (u16vector 1 2))
      (equal? (s16vector 1 2) (s16vector 1)) (eqv? (s16vector) (s16vector))
      (equal? (list (f64vector 1.5)) (list (f64vector 1.5))) (equal? (u8vector 1) (bytevector 1)))

;; Each type's library: every kind of procedure, on the s16 examples of SRFI 160's tests and on
;; the other types.
(define s5 (s16vector 1 2 3 4 5))
(show (s16vector-unfold (lambda (i x) (values x (+ x 1))) 5 10)
      (s16vector-unfold-right (lambda (i x) (values x (+ x 1))) 5 10))
(show (s16vector-copy s5 1 3) (s16vector-reverse-copy s5) (s16vector-append s5 s5)
      (s16vector-concatenate (list s5 s5)) (s16vector-append-subvectors s5 1 3 s5 1 3))
(show (s16vector-empty? (s16vector)) (s16vector= (s16vector 1 2 3) (s16vector 1 2 3) (s16vector 1 2 3))
      (s16vector= (s16vector 1 2 3) (s16vector 1 2)))
(show (s16vector-take s5 2) (s16vector-take-right s5 2) (s16vector-drop s5 2) (s16vector-drop-right s5 2)
      (s16vector-segment s5 2))
(show (s16vector-fold - 0 s5) (s16vector-fold list 0 (s16vector 1 2 3) (s16vector 4 5 6))
      (s16vector-fold-right list 0 (s16vector 1 2 3) (s16vector 4 5 6)))
(show (s16vector-map - s5) (s16vector-map - s5 s5 s5) (s16vector-count odd? s5)
      (s16vector-count > s5 (s16vector 9 2 1 5 3)) (s16vector-cumulate + 0 s5))
(let ((v (s16vector-copy s5)) (r '()))
  (s16vector-map! - v)
  (s16vector-for-each (lambda (x) (set! r (cons x r))) v)
  (show v r))
(show (s16vector-index even? s5) (s16vector-index-right even? s5) (s16vector-skip odd? s5)
      (s16vector-skip-right odd? s5))
(show (s16vector-any (lambda (x) (and (even? x) (* x 2))) s5) (s16vector-every exact? s5)
      (s16vector-every odd? s5) (s16vector-any odd? (s16vector)))
(call-with-values (lambda () (s16vector-partition odd? s5)) show)
(show (s16vector-filter odd? s5) (s16vector-remove odd? s5))
(let ((v (s16vector 1 2 3 4 5)))
  (s16vector-swap! v 0 4)
  (show v)
  (s16vector-fill! v 9 1 3)
  (show v)
  (s16vector-reverse! v)
  (show v)
  (s16vector-copy! v 0 s5 3)
  (show v)
  (s16vector-reverse-copy! v 2 s5 0 3)
  (show v))
(show (reverse-s16vector->list s5) (reverse-s16vector->list s5 1 3) (reverse-list->s16vector '(1 2 3))
      (s16vector->vector s5 1 4) (vector->s16vector #(1 2 3 4 5) 1 4))
(let* ((g (make-s16vector-generator (s16vector 1 2))) (a (g)) (b (g)))
  (show a b (eof-object? (g))))
(let ((p (open-output-string)))
  (write-s16vector s5 p)
  (show (get-output-string p)))

;; The other types, through the same procedures.
(show (u8vector->list (u8vector-map (lambda (x) (* x 2)) (u8vector 1 2 3))) (u8vector-fold + 0 (u8vector 1 2 3))
      (u8vector->vector (u8vector 1 2)) (u8vector->list (vector->u8vector #(3 4))) (u8vector->list (u8vector-reverse-copy (u8vector 1 2 3))))
(show (s8vector-filter negative? (s8vector -1 2 -3)) (u16vector-segment (u16vector 1 2 3 4 5) 2)
      (u32vector-append (u32vector 1) (u32vector 4294967295)) (s32vector-index zero? (s32vector 1 0 2)))
(show (u64vector-map (lambda (x) (- 18446744073709551615 x)) (u64vector 0 1))
      (s64vector-fold + 0 (s64vector 9223372036854775807 -9223372036854775808)))
(show (f32vector-map (lambda (x) (* x 2.0)) (f32vector 1.5 0.25)) (f64vector-cumulate + 0.0 (f64vector 0.5 0.25))
      (f32vector->list (f32vector 0.1 0.2)) (f64vector= (f64vector 1.0) (f64vector 1.0)))
(show (c64vector-map (lambda (x) (* x 2.0)) (c64vector 1.0+1.0i 0.5)) (c128vector->list (c128vector 1.0 2.0-1.0i))
      (c128vector-append (c128vector 1.0) (c128vector 0.0+1.0i)) (c64vector->vector (c64vector 1.5)))
(let ((v (make-f64vector 3 0.0)))
  (f64vector-fill! v 1.5)
  (f64vector-copy! v 0 (f64vector 2.5) 0 1)
  (show v (f64vector-copy v 1)))
(let ((v (make-u8vector 3 0)))
  (u8vector-fill! v 7 1)
  (u8vector-copy! v 0 (u8vector 9))
  (show (u8vector->list v)))
