;;; SRFI 27's core generator and record type, which the sample's 27/mrg32k3a.scm requires (its
;;; "Required" sections): truffle-scheme's, in place of the sample's mrg32k3a-a.scm (the core
;;; generator in Scheme integers) and its Scheme 48 package's record type (design.md D21, "Random
;;; sources"). The generator is Java (SrfiNumPrimitives): a packed state is a mutable vector of six
;;; fixnums that only the primitives touch, stepped as mrg32k3a-a.scm steps its state, so the
;;; values are the sample's.

;; The record type: a random source holds its procedures, which close over its packed state.
(define-record-type random-source
  (:random-source-make state-ref state-set! randomize! pseudo-randomize! make-integers make-reals)
  :random-source?
  (state-ref :random-source-state-ref)
  (state-set! :random-source-state-set!)
  (randomize! :random-source-randomize!)
  (pseudo-randomize! :random-source-pseudo-randomize!)
  (make-integers :random-source-make-integers)
  (make-reals :random-source-make-reals))

;; who's error, unless s is a random source.
(define (:random-source-check who s)
  (if (not (:random-source? s))
      (error (string-append (symbol->string who) ": argument 1 is not a random source") s)))

;; A packed state: a new one from #(x10 x11 x12 x20 x21 x22), which mrg32k3a.scm has checked.
(define (mrg32k3a-pack-state unpacked-state)
  (%mrg32k3a-pack-state unpacked-state))

;; An unpacked state: a copy, so that the packed one is never handed out.
(define (mrg32k3a-unpack-state state)
  (vector-copy state))

;; The integers' range: m1, the generator's own, as mrg32k3a-a.scm's (fixnums are 64-bit here).
(define (mrg32k3a-random-range)
  4294967087)

(define (mrg32k3a-random-integer state range)
  (%mrg32k3a-random-integer state range))

(define (mrg32k3a-random-real state)
  (%mrg32k3a-random-real state))
