;; SRFI 143 against chibi-scheme's: every procedure, a line per call, on the fixnums both have, with
;; results within both ranges. chibi's fixnums are 62 bits wide, ours 64 (fx-width 64, plan.md
;; M15-32), so the two depart, by design, where the range shows (design.md D19), which
;; tests/srfi-ours/143/edges.scm checks of ours:
;; - fx-width, fx-greatest and fx-least are chibi's 62, 2^61 - 1 and -2^61 (fixnum.scm, which
;;   computes them from its own fixnums), ours 64, 2^63 - 1 and -2^63; fx+/carry, fx-/carry and
;;   fx*/carry divide by 2^fx-width, so they differ once a result passes 2^61.
;; - chibi's fx+ and the rest are R7RS's +, ..., which go on into bignums, where SRFI 143's fixnum
;;   rule makes a result past the range "an error", raised here; so are a shift count past
;;   fx-width - 1 and a bit index of fx-width or more (fxbit-set?, fxcopy-bit), which chibi takes.
(import (scheme base) (scheme cxr) (scheme write) (srfi 143))

(define numbers (list 0 1 -1 2 -2 7 -8 100 -100 1073741823 -1073741824))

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

;; (name x ...) and its values, a line each, for each list of arguments.
(define (each name proc . lists)
  (for-each (lambda (args) (show (cons name args) (call-with-values (lambda () (apply proc args)) list)))
            (apply combinations lists)))

(each 'fixnum? fixnum? (append numbers (list 1.0 'a (expt 2 70))))
(each 'fx=? fx=? numbers numbers)
(each 'fx<? fx<? numbers numbers)
(each 'fx>? fx>? numbers numbers)
(each 'fx<=? fx<=? numbers numbers)
(each 'fx>=? fx>=? numbers numbers)
(show 'n-ary (list (fx=? 1 1 1) (fx<? 1 2 3) (fx<? 1 3 2) (fx>? 3 2 1) (fx<=? 1 1 2) (fx>=? 2 2 3)
                   (fxmax 3 9 -4) (fxmin 3 9 -4) (fxand 7 6 12) (fxior 1 2 4) (fxxor 1 3 7)))
(each 'fxzero? fxzero? numbers)
(each 'fxpositive? fxpositive? numbers)
(each 'fxnegative? fxnegative? numbers)
(each 'fxodd? fxodd? numbers)
(each 'fxeven? fxeven? numbers)
(each 'fxmax fxmax numbers numbers)
(each 'fxmin fxmin numbers numbers)

(each 'fx+ fx+ numbers numbers)
(each 'fx- fx- numbers numbers)
(each 'fx* fx* numbers numbers)
(each 'fxneg fxneg numbers)
(each 'fxabs fxabs numbers)
(each 'fxsquare fxsquare numbers)
(each 'fxsqrt fxsqrt (list 0 1 2 3 4 15 16 17 1073741823 (* 1073741823 1073741823)))
(each 'fxquotient fxquotient numbers (list 1 -1 2 -2 7 -8 100 -100 1073741823 -1073741824))
(each 'fxremainder fxremainder numbers (list 1 -1 2 -2 7 -8 100 -100 1073741823 -1073741824))

(each 'fx+/carry fx+/carry numbers numbers (list 0 1 -1 1073741823))
(each 'fx-/carry fx-/carry numbers numbers (list 0 1 -1 1073741823))
(each 'fx*/carry fx*/carry numbers numbers (list 0 1 -1 1073741823))

(each 'fxnot fxnot numbers)
(each 'fxand fxand numbers numbers)
(each 'fxior fxior numbers numbers)
(each 'fxxor fxxor numbers numbers)
(each 'fxarithmetic-shift fxarithmetic-shift numbers '(0 1 2 20 -1 -2 -20 -40))
(each 'fxarithmetic-shift-left fxarithmetic-shift-left numbers '(0 1 2 20))
(each 'fxarithmetic-shift-right fxarithmetic-shift-right numbers '(0 1 2 20 40))
(each 'fxbit-count fxbit-count numbers)
(each 'fxlength fxlength numbers)
(each 'fxif fxif numbers numbers (list 0 -1 1073741823))
(each 'fxbit-set? fxbit-set? '(0 1 2 29 30 31 60) numbers)
(each 'fxcopy-bit fxcopy-bit '(0 1 2 29 30 31 50) numbers '(#t #f))
(each 'fxfirst-set-bit fxfirst-set-bit numbers)
(each 'fxbit-field fxbit-field numbers '(0 1 3) '(3 4 10 31 40))
(each 'fxbit-field-rotate fxbit-field-rotate numbers '(0 1 -1 3 7) '(0 1 3) '(4 10 31))
(each 'fxbit-field-reverse fxbit-field-reverse numbers '(0 1 3) '(4 10 31))
