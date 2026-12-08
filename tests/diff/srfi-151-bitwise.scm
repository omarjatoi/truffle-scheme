;; SRFI 151 against chibi-scheme's: every procedure, a line per call, on fixnums (ours are 64-bit,
;; chibi's 62-bit), non-negative bignums, past our fixnum range's end too, and negative integers
;; within chibi's fixnums; shifts by 63, 64 and more; fields that cross bit 63. chibi departs from
;; SRFI 151 in the rest (design.md D19), which tests/srfi-ours/151/edges.scm checks of ours:
;; - On negative bignums (below chibi's -2^62), bit-count, integer-length, bit-set? and the
;;   procedures over them compute with another integer's bits, as if the magnitude's: chibi's
;;   (bit-count -9223372036854775808) is 1 and its integer-length 64, where "every integer
;;   represents a semi-infinite bitstring" in "two's-complement representation", -2^63's 63 zeros
;;   below its ones, and "(bit-count (- (expt 2 100))) => 100".
;; - A negative integer shifted right by 64 bits or more is 0, (arithmetic-shift -1 -64) and
;;   (bit-field -1 64 65) among them, where "(arithmetic-shift -100000000000000000000000000000000
;;   -100) => -79": a right shift of a negative integer never reaches 0.
;; - (bitwise-eqv) is 0, and (bitwise-eqv 1 2 (expt 2 70)) not (bitwise-eqv 1 (bitwise-eqv 2 (expt 2
;;   70))): "When passed no arguments, the procedures return the identity values -1, 0, 0, and -1",
;;   and bitwise-eqv "produces (bitwise-eqv a (bitwise-eqv b c))".
;; - bitwise-fold and bitwise-for-each never end on a negative integer, where they process the bits
;;   "from bit #0 (inclusive) to bit (integer-length i) (exclusive)".
;; - bit-field-rotate of a field of no bits (start = end) divides by zero, as the sample does, where
;;   it "returns i with the field cyclically permuted": i itself.
(import (scheme base) (scheme cxr) (scheme write) (srfi 151))

(define max-fixnum 9223372036854775807)

(define non-negative
  (list 0 1 7 1073741823 4611686018427387903 max-fixnum (+ max-fixnum 1)
        (- (expt 2 64) 1) (expt 2 64) (- (expt 2 100) 1) 98765432109876543210987654321))

(define negative (list -1 -8 -1073741824 -4611686018427387903 -4611686018427387904))

(define numbers (append non-negative negative))

(define (show label value)
  (write label)
  (display " => ")
  (write value)
  (newline))

;; Each combination of the lists' elements, a list.
(define (combinations . lists)
  (if (null? lists)
      '(())
      (let ((rest (apply combinations (cdr lists))))
        (apply append (map (lambda (x) (map (lambda (r) (cons x r)) rest)) (car lists))))))

;; (name x ...) and its result, a line each, for each list of arguments.
(define (calls name proc arguments)
  (for-each (lambda (args) (show (cons name args) (apply proc args))) arguments))

(define (each name proc . lists)
  (calls name proc (apply combinations lists)))

(each 'bitwise-not bitwise-not numbers)
(each 'bit-count bit-count numbers)
(each 'integer-length integer-length numbers)
(each 'first-set-bit first-set-bit numbers)
(each 'first-set-bit first-set-bit (map (lambda (i) (expt 2 i)) '(0 30 31 62 63 64 99)))
(each 'first-set-bit first-set-bit (map (lambda (i) (- (expt 2 i))) '(0 30 31 62)))

(each 'bitwise-and bitwise-and numbers numbers)
(each 'bitwise-ior bitwise-ior numbers numbers)
(each 'bitwise-xor bitwise-xor numbers numbers)
(each 'bitwise-eqv bitwise-eqv numbers numbers)
(each 'bitwise-nand bitwise-nand numbers numbers)
(each 'bitwise-nor bitwise-nor numbers numbers)
(each 'bitwise-andc1 bitwise-andc1 numbers numbers)
(each 'bitwise-andc2 bitwise-andc2 numbers numbers)
(each 'bitwise-orc1 bitwise-orc1 numbers numbers)
(each 'bitwise-orc2 bitwise-orc2 numbers numbers)
(each 'any-bit-set? any-bit-set? numbers numbers)
(each 'every-bit-set? every-bit-set? numbers numbers)
(show 'n-ary (list (bitwise-and) (bitwise-ior) (bitwise-xor)
                   (bitwise-and -1 max-fixnum (expt 2 64) 7) (bitwise-ior 1 2 (expt 2 70) -8)
                   (bitwise-xor 1 (expt 2 70) 3 (expt 2 70)) (bitwise-and (+ (expt 2 70) 5) 7 -1)))

(each 'arithmetic-shift arithmetic-shift numbers '(0 1 2 30 31 32 62 63 64 65 100 -1 -2 -30 -31 -62 -63))
(each 'arithmetic-shift arithmetic-shift non-negative '(-64 -65 -100))

(each 'bitwise-if bitwise-if (list 0 -1 -8 (expt 2 64) #x5555555555555555)
      (list -1 max-fixnum (- (expt 2 100) 1) -1073741824)
      (list 0 7 (- (expt 2 64) 1)))

(define indexes '(0 1 30 31 62 63 64 65 100))

(each 'bit-set? bit-set? indexes numbers)
(each 'copy-bit copy-bit indexes numbers '(#t #f))
(each 'bit-swap bit-swap '(0 63 64) '(1 62 100) numbers)

;; (name n x ... start end) for fields of each width; a negative integer's starts below bit 64
;; (chibi's shift above).
(define (field name proc widths . extra)
  (calls name proc
         (apply append
                (map (lambda (numbers starts)
                       (map (lambda (c)
                              (let ((n (car c)) (start (cadr c)) (width (caddr c)))
                                (cons n (append (cdddr c) (list start (+ start width))))))
                            (apply combinations numbers starts widths extra)))
                     (list non-negative negative)
                     '((0 1 31 62 63 64 100) (0 1 31 62 63))))))

(define widths '(0 1 2 31 63 64 65))

(field 'bit-field bit-field widths)
(field 'bit-field-any? bit-field-any? widths)
(field 'bit-field-every? bit-field-every? widths)
(field 'bit-field-clear bit-field-clear widths)
(field 'bit-field-set bit-field-set widths)
(field 'bit-field-replace bit-field-replace widths '(-1 5 #x5555555555555555))
(field 'bit-field-replace-same bit-field-replace-same widths '(-1 5 #x5555555555555555))
;; Not of no bits: chibi's, the sample's, divides the count by the width (tests/srfi-ours/151).
(field 'bit-field-rotate bit-field-rotate (cdr widths) '(0 1 -1 63 200))
(field 'bit-field-reverse bit-field-reverse widths)

(each 'bits->list bits->list non-negative)
(each 'bits->list bits->list (list 0 6 (expt 2 64)) '(0 3 64 66))
(each 'bits->vector bits->vector (list 6 (expt 2 64)) '(4 65))
(each 'list->bits list->bits (list '() '(#t) '(#f #t #t) (make-list 64 #t) (append (make-list 63 #f) '(#t))))
(each 'vector->bits vector->bits (list '#() '#(#f #t #t) (make-vector 65 #t)))
(show 'bits (list (bits) (bits #t #f #t) (apply bits (make-list 64 #t))))
(each 'bitwise-fold (lambda (n) (bitwise-fold cons '() n)) (list 0 6 (+ (expt 2 64) 1)))
(each 'bitwise-for-each
      (lambda (n) (let ((count 0))
                    (bitwise-for-each (lambda (b) (if b (set! count (+ count 1)))) n)
                    count))
      (list 0 7 max-fixnum (- (expt 2 64) 1)))
(show 'bitwise-unfold
      (list (bitwise-unfold (lambda (i) (= i 10)) even? (lambda (i) (+ i 1)) 0)
            (bitwise-unfold (lambda (i) (> i 64)) (lambda (i) (= i 64)) (lambda (i) (+ i 1)) 0)))
(each 'make-bitwise-generator
      (lambda (n) (let ((g (make-bitwise-generator n)))
                    (let loop ((i 0) (acc '()))
                      (if (= i 70) (reverse acc) (loop (+ i 1) (cons (g) acc))))))
      (list 6 -6 (+ max-fixnum 1) -4611686018427387904))
