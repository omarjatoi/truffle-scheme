;; The SRFI 151 and SRFI 143 procedures the HAMT (hamt.scm) uses, ours, until (srfi 151) and (srfi
;; 143) are libraries (plan.md M15-31, M15-32), when hamt.scm imports them instead. Each means what
;; SRFI 151's does on the integers the HAMT gives it: bit-field, bit-set?, copy-bit and
;; first-set-bit on any exact integer (floor division is two's complement's shift), bit-count and
;; bitwise-and on non-negative ones, the HAMT's bitmaps (below 2^32), a nibble at a time.

;; SRFI 143's fx-width: a fixnum is a Java long (design.md D1).
(define fx-width 64)

(define nibble-bit-counts (bytevector 0 1 1 2 1 2 2 3 1 2 2 3 2 3 3 4))

;; The bitwise and of two nibbles, a and b, at (+ (* 16 a) b).
(define nibble-ands
  (let ((table (make-bytevector 256 0)))
    (do ((i 0 (+ i 1))) ((= i 256) table)
      (let loop ((a (quotient i 16)) (b (remainder i 16)) (bit 1) (and-bits 0))
        (if (or (zero? a) (zero? b))
            (bytevector-u8-set! table i and-bits)
            (loop (quotient a 2) (quotient b 2) (* bit 2)
                  (if (and (odd? a) (odd? b)) (+ and-bits bit) and-bits)))))))

(define (bit-count n)
  (let loop ((n n) (count 0))
    (if (zero? n)
        count
        (loop (quotient n 16)
              (+ count (bytevector-u8-ref nibble-bit-counts (remainder n 16)))))))

(define (bitwise-and a b)
  (let loop ((a a) (b b) (scale 1) (result 0))
    (if (or (zero? a) (zero? b))
        result
        (loop (quotient a 16) (quotient b 16) (* scale 16)
              (+ result
                 (* scale (bytevector-u8-ref nibble-ands
                                             (+ (* 16 (remainder a 16)) (remainder b 16)))))))))

(define (bit-field n start end)
  (floor-remainder (floor-quotient n (expt 2 start)) (expt 2 (- end start))))

(define (bit-set? index n)
  (odd? (floor-quotient n (expt 2 index))))

(define (copy-bit index n bit)
  (cond ((eq? (bit-set? index n) (if bit #t #f)) n)
        (bit (+ n (expt 2 index)))
        (else (- n (expt 2 index)))))

(define (first-set-bit n)
  (if (zero? n)
      -1
      (let loop ((n n) (index 0))
        (if (odd? n) index (loop (floor-quotient n 2) (+ index 1))))))
