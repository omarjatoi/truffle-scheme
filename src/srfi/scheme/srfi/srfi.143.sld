;; SRFI 143, Fixnums (docs/srfi.md; plan.md M15-32): our fixnums are the exact integers a Java long
;; holds, from -2^63 to 2^63 - 1, so fx-width is 64. Every procedure is a Java primitive
;; (SrfiNumPrimitives) with a specialization on longs, and SRFI 143's fixnum rule is raised, as
;; design.md D21 treats "it is an error": an argument that is no fixnum, or a result past the range,
;; is an error, never a bignum and never wrapped; so is a shift count past 63 or a bit index past 63
;; (fxbit-set?, fxcopy-bit), which SRFI 143 makes an error too. Ours: the sample's srfi-143.sld
;; chose the bitwise core by implementation, and its portable fixnums were 24 bits wide.
(define-library (srfi 143)
  (import (scheme base)
          (rename (only (r7rs %primitives)
                        %srfi-143-fixnum? %srfi-143-fx=? %srfi-143-fx<? %srfi-143-fx>?
                        %srfi-143-fx<=? %srfi-143-fx>=? %srfi-143-fxzero? %srfi-143-fxpositive?
                        %srfi-143-fxnegative? %srfi-143-fxodd? %srfi-143-fxeven? %srfi-143-fxmax
                        %srfi-143-fxmin %srfi-143-fx+ %srfi-143-fx- %srfi-143-fxneg %srfi-143-fx*
                        %srfi-143-fxquotient %srfi-143-fxremainder %srfi-143-fxabs
                        %srfi-143-fxsquare %srfi-143-fxsqrt %srfi-143-fx+/carry
                        %srfi-143-fx-/carry %srfi-143-fx*/carry %srfi-143-fxnot %srfi-143-fxand
                        %srfi-143-fxior %srfi-143-fxxor %srfi-143-fxarithmetic-shift
                        %srfi-143-fxarithmetic-shift-left %srfi-143-fxarithmetic-shift-right
                        %srfi-143-fxbit-count %srfi-143-fxlength %srfi-143-fxif
                        %srfi-143-fxbit-set? %srfi-143-fxcopy-bit %srfi-143-fxfirst-set-bit
                        %srfi-143-fxbit-field %srfi-143-fxbit-field-rotate
                        %srfi-143-fxbit-field-reverse)
                  (%srfi-143-fixnum? fixnum?)
                  (%srfi-143-fx=? fx=?)
                  (%srfi-143-fx<? fx<?)
                  (%srfi-143-fx>? fx>?)
                  (%srfi-143-fx<=? fx<=?)
                  (%srfi-143-fx>=? fx>=?)
                  (%srfi-143-fxzero? fxzero?)
                  (%srfi-143-fxpositive? fxpositive?)
                  (%srfi-143-fxnegative? fxnegative?)
                  (%srfi-143-fxodd? fxodd?)
                  (%srfi-143-fxeven? fxeven?)
                  (%srfi-143-fxmax fxmax)
                  (%srfi-143-fxmin fxmin)
                  (%srfi-143-fx+ fx+)
                  (%srfi-143-fx- fx-)
                  (%srfi-143-fxneg fxneg)
                  (%srfi-143-fx* fx*)
                  (%srfi-143-fxquotient fxquotient)
                  (%srfi-143-fxremainder fxremainder)
                  (%srfi-143-fxabs fxabs)
                  (%srfi-143-fxsquare fxsquare)
                  (%srfi-143-fxsqrt fxsqrt)
                  (%srfi-143-fx+/carry fx+/carry)
                  (%srfi-143-fx-/carry fx-/carry)
                  (%srfi-143-fx*/carry fx*/carry)
                  (%srfi-143-fxnot fxnot)
                  (%srfi-143-fxand fxand)
                  (%srfi-143-fxior fxior)
                  (%srfi-143-fxxor fxxor)
                  (%srfi-143-fxarithmetic-shift fxarithmetic-shift)
                  (%srfi-143-fxarithmetic-shift-left fxarithmetic-shift-left)
                  (%srfi-143-fxarithmetic-shift-right fxarithmetic-shift-right)
                  (%srfi-143-fxbit-count fxbit-count)
                  (%srfi-143-fxlength fxlength)
                  (%srfi-143-fxif fxif)
                  (%srfi-143-fxbit-set? fxbit-set?)
                  (%srfi-143-fxcopy-bit fxcopy-bit)
                  (%srfi-143-fxfirst-set-bit fxfirst-set-bit)
                  (%srfi-143-fxbit-field fxbit-field)
                  (%srfi-143-fxbit-field-rotate fxbit-field-rotate)
                  (%srfi-143-fxbit-field-reverse fxbit-field-reverse)))
  (export fx-width fx-greatest fx-least)
  (export fixnum? fx=? fx<? fx>? fx<=? fx>=?
          fxzero? fxpositive? fxnegative?
          fxodd? fxeven? fxmax fxmin)
  (export fx+ fx- fxneg fx* fxquotient fxremainder
          fxabs fxsquare fxsqrt)
  (export fx+/carry fx-/carry fx*/carry)
  (export fxnot fxand fxior fxxor fxarithmetic-shift
          fxarithmetic-shift-left fxarithmetic-shift-right
          fxbit-count fxlength fxif fxbit-set? fxcopy-bit
          fxfirst-set-bit fxbit-field
          fxbit-field-rotate fxbit-field-reverse)
  (begin
    (define fx-width 64)
    (define fx-greatest 9223372036854775807)
    (define fx-least -9223372036854775808)))
