;;; SRFI 14, Character-set Library: the procedures of (srfi 14) (srfi.14.sld), ours. A char-set
;;; is a record holding its bits, an inversion list of code points, which the Java primitives
;;; %srfi-14-... build and combine (SrfiStrPrimitives.java). This file has what takes several
;;; sets (the n-ary algebra, as binary primitives folded over the arguments) and what calls a
;;; procedure (fold, map, filter, ...), which no primitive may (AGENTS.md rule 1).

(define-record-type <char-set>
  (%make-char-set bits)
  char-set?
  (bits %char-set-bits))

;; The bits of cs, argument position of who, which needs a char-set.
(define (%bits who position cs)
  (if (char-set? cs)
      (%char-set-bits cs)
      (%not-a who position "char-set" cs)))

(define (%not-a who position what x)
  (error (string-append who ": argument " (number->string position) " is not a " what) x))

;; The bits of an optional base set: the empty set's when there is none.
(define (%base-bits who position base)
  (if (null? base) %empty (%bits who position (car base))))

(define %empty (%srfi-14-standard 15))
(define %full (%srfi-14-standard 16))

;; How many characters a procedure that builds a set one character at a time collects in a list
;; before it adds them to the set's bits: filtering or mapping a large set makes no list as long
;; as the set, and adds to the bits once per chunk, not once per character.
(define %chunk 4096)

;;; Predicates and comparison

(define (char-set= . css)
  (let loop ((css css) (position 1) (first #f) (same #t))
    (if (null? css)
        same
        (let ((bits (%bits "char-set=" position (car css))))
          (loop (cdr css) (+ position 1) (or first bits) (and same (or (not first) (equal? first bits))))))))

(define (char-set<= . css)
  (let loop ((css css) (position 1) (previous #f) (ordered #t))
    (if (null? css)
        ordered
        (let ((bits (%bits "char-set<=" position (car css))))
          (loop (cdr css) (+ position 1) bits (and ordered (or (not previous) (%srfi-14-subset? previous bits))))))))

;; A non-negative fixnum, the same for sets that are char-set=; below bound unless that is 0 or
;; absent.
(define (char-set-hash cs . bound)
  (let ((hash (%srfi-14-hash (%bits "char-set-hash" 1 cs))))
    (cond ((or (null? bound) (eqv? (car bound) 0)) hash)
          ((and (exact-integer? (car bound)) (positive? (car bound))) (modulo hash (car bound)))
          (else (%not-a "char-set-hash" 2 "non-negative exact integer" (car bound))))))

;;; Iterating over character sets: a cursor is the code point of its character, and the cursor
;;; past the end is #f.

(define (char-set-cursor cs)
  (%srfi-14-next (%bits "char-set-cursor" 1 cs) 0))

(define (char-set-ref cs cursor)
  (if (and (exact-integer? cursor) (%srfi-14-contains? (%bits "char-set-ref" 1 cs) (integer->char cursor)))
      (integer->char cursor)
      (%not-a "char-set-ref" 2 "cursor of a character of the set" cursor)))

(define (char-set-cursor-next cs cursor)
  (let ((bits (%bits "char-set-cursor-next" 1 cs)))
    (if (exact-integer? cursor)
        (%srfi-14-next bits (+ cursor 1))
        (%not-a "char-set-cursor-next" 2 "cursor of a character of the set" cursor))))

(define (end-of-char-set? cursor)
  (not cursor))

(define (char-set-fold kons knil cs)
  (let ((bits (%bits "char-set-fold" 3 cs)))
    (let loop ((cursor (%srfi-14-next bits 0)) (acc knil))
      (if cursor
          (loop (%srfi-14-next bits (+ cursor 1)) (kons (integer->char cursor) acc))
          acc))))

(define (char-set-for-each proc cs)
  (let ((bits (%bits "char-set-for-each" 2 cs)))
    (let loop ((cursor (%srfi-14-next bits 0)))
      (when cursor
        (proc (integer->char cursor))
        (loop (%srfi-14-next bits (+ cursor 1)))))))

;; The set of the characters that (f seed), (f (g seed)), ... give until (p seed) is true, added
;; to the bits of base.
(define (%unfold who p f g seed bits)
  (let loop ((seed seed) (bits bits) (chars '()) (n 0))
    (if (p seed)
        (%make-char-set (%srfi-14-adjoin who 2 bits chars))
        (let ((c (f seed)))
          (unless (char? c)
            (error (string-append who ": argument 2 returned a non-character") c))
          (if (< n %chunk)
              (loop (g seed) bits (cons c chars) (+ n 1))
              (loop (g seed) (%srfi-14-adjoin who 2 bits (cons c chars)) '() 0))))))

(define (char-set-unfold p f g seed . base)
  (%unfold "char-set-unfold" p f g seed (%base-bits "char-set-unfold" 5 base)))

(define (char-set-unfold! p f g seed base)
  (%unfold "char-set-unfold!" p f g seed (%bits "char-set-unfold!" 5 base)))

(define (char-set-map proc cs)
  (let ((source (%bits "char-set-map" 2 cs)))
    (let loop ((cursor (%srfi-14-next source 0)) (bits %empty) (chars '()) (n 0))
      (if cursor
          (let ((c (proc (integer->char cursor)))
                (next (%srfi-14-next source (+ cursor 1))))
            (unless (char? c)
              (error "char-set-map: argument 1 returned a non-character" c))
            (if (< n %chunk)
                (loop next bits (cons c chars) (+ n 1))
                (loop next (%srfi-14-adjoin "char-set-map" 1 bits (cons c chars)) '() 0)))
          (%make-char-set (%srfi-14-adjoin "char-set-map" 1 bits chars))))))

;;; Creating character sets

(define (char-set-copy cs)
  (%make-char-set (%bits "char-set-copy" 1 cs)))

(define (char-set . chars)
  (%make-char-set (%srfi-14-adjoin "char-set" -1 %empty chars)))

(define (list->char-set chars . base)
  (%make-char-set (%srfi-14-adjoin "list->char-set" 1 (%base-bits "list->char-set" 2 base) chars)))

(define (list->char-set! chars base)
  (%make-char-set (%srfi-14-adjoin "list->char-set!" 1 (%bits "list->char-set!" 2 base) chars)))

(define (string->char-set s . base)
  (%make-char-set (%srfi-14-string (%base-bits "string->char-set" 2 base) s)))

(define (string->char-set! s base)
  (%make-char-set (%srfi-14-string (%bits "string->char-set!" 2 base) s)))

(define (%filter who pred cs bits)
  (let ((source (%bits who 2 cs)))
    (let loop ((cursor (%srfi-14-next source 0)) (bits bits) (chars '()) (n 0))
      (if cursor
          (let ((c (integer->char cursor))
                (next (%srfi-14-next source (+ cursor 1))))
            (cond ((not (pred c)) (loop next bits chars n))
                  ((< n %chunk) (loop next bits (cons c chars) (+ n 1)))
                  (else (loop next (%srfi-14-adjoin who 2 bits (cons c chars)) '() 0))))
          (%make-char-set (%srfi-14-adjoin who 2 bits chars))))))

(define (char-set-filter pred cs . base)
  (%filter "char-set-filter" pred cs (%base-bits "char-set-filter" 3 base)))

(define (char-set-filter! pred cs base)
  (%filter "char-set-filter!" pred cs (%bits "char-set-filter!" 3 base)))

;; error? is the SRFI's, which never applies here: every UCS character is a character, and the
;; codes in the range that are none are ignored (%srfi-14-range).
(define (ucs-range->char-set lower upper . rest)
  (%make-char-set
   (%srfi-14-range (if (and (pair? rest) (pair? (cdr rest)))
                       (%bits "ucs-range->char-set" 4 (cadr rest))
                       %empty)
                   lower upper)))

(define (ucs-range->char-set! lower upper error? base)
  (%make-char-set (%srfi-14-range (%bits "ucs-range->char-set!" 4 base) lower upper)))

(define (->char-set x)
  (cond ((char-set? x) x)
        ((string? x) (string->char-set x))
        ((char? x) (char-set x))
        (else (%not-a "->char-set" 1 "char-set, string or character" x))))

;;; Querying character sets

(define (char-set->list cs)
  (%srfi-14-list (%bits "char-set->list" 1 cs)))

(define (char-set->string cs)
  (%srfi-14-string-of (%bits "char-set->string" 1 cs)))

(define (char-set-size cs)
  (%srfi-14-size (%bits "char-set-size" 1 cs)))

(define (char-set-count pred cs)
  (let ((bits (%bits "char-set-count" 2 cs)))
    (let loop ((cursor (%srfi-14-next bits 0)) (n 0))
      (if cursor
          (loop (%srfi-14-next bits (+ cursor 1)) (if (pred (integer->char cursor)) (+ n 1) n))
          n))))

(define (char-set-contains? cs c)
  (%srfi-14-contains? (%bits "char-set-contains?" 1 cs) c))

;; #t for the empty set; else #f as soon as pred gives #f, or pred's value for the last character,
;; called in tail position.
(define (char-set-every pred cs)
  (let ((bits (%bits "char-set-every" 2 cs)))
    (let loop ((cursor (%srfi-14-next bits 0)))
      (or (not cursor)
          (let ((next (%srfi-14-next bits (+ cursor 1))))
            (if next
                (and (pred (integer->char cursor)) (loop next))
                (pred (integer->char cursor))))))))

(define (char-set-any pred cs)
  (let ((bits (%bits "char-set-any" 2 cs)))
    (let loop ((cursor (%srfi-14-next bits 0)))
      (and cursor
           (let ((next (%srfi-14-next bits (+ cursor 1))))
             (if next
                 (or (pred (integer->char cursor)) (loop next))
                 (pred (integer->char cursor))))))))

;;; Character-set algebra

(define (char-set-adjoin cs . chars)
  (%make-char-set (%srfi-14-adjoin "char-set-adjoin" -2 (%bits "char-set-adjoin" 1 cs) chars)))

(define (char-set-adjoin! cs . chars)
  (%make-char-set (%srfi-14-adjoin "char-set-adjoin!" -2 (%bits "char-set-adjoin!" 1 cs) chars)))

(define (char-set-delete cs . chars)
  (%make-char-set (%srfi-14-delete "char-set-delete" -2 (%bits "char-set-delete" 1 cs) chars)))

(define (char-set-delete! cs . chars)
  (%make-char-set (%srfi-14-delete "char-set-delete!" -2 (%bits "char-set-delete!" 1 cs) chars)))

(define (char-set-complement cs)
  (%make-char-set (%srfi-14-complement (%bits "char-set-complement" 1 cs))))

(define (char-set-complement! cs)
  (%make-char-set (%srfi-14-complement (%bits "char-set-complement!" 1 cs))))

;; op folded over the bits of css, from the bits init, the first of css at position.
(define (%fold-bits who op init css position)
  (let loop ((css css) (position position) (bits init))
    (if (null? css)
        bits
        (loop (cdr css) (+ position 1) (op bits (%bits who position (car css)))))))

(define (char-set-union . css)
  (%make-char-set (%fold-bits "char-set-union" %srfi-14-union %empty css 1)))

(define (char-set-union! cs . css)
  (%make-char-set (%fold-bits "char-set-union!" %srfi-14-union %empty (cons cs css) 1)))

(define (char-set-intersection . css)
  (%make-char-set (%fold-bits "char-set-intersection" %srfi-14-intersection %full css 1)))

(define (char-set-intersection! cs . css)
  (%make-char-set (%fold-bits "char-set-intersection!" %srfi-14-intersection %full (cons cs css) 1)))

(define (char-set-difference cs . css)
  (%make-char-set (%srfi-14-difference (%bits "char-set-difference" 1 cs)
                                       (%fold-bits "char-set-difference" %srfi-14-union %empty css 2))))

(define (char-set-difference! cs . css)
  (%make-char-set (%srfi-14-difference (%bits "char-set-difference!" 1 cs)
                                       (%fold-bits "char-set-difference!" %srfi-14-union %empty css 2))))

(define (char-set-xor . css)
  (%make-char-set (%fold-bits "char-set-xor" %srfi-14-xor %empty css 1)))

(define (char-set-xor! cs . css)
  (%make-char-set (%fold-bits "char-set-xor!" %srfi-14-xor %empty (cons cs css) 1)))

;; The difference of cs1 and the others' union, and their intersection: cs1 partitioned.
(define (%diff+intersection who cs css)
  (let ((bits (%bits who 1 cs))
        (others (%fold-bits who %srfi-14-union %empty css 2)))
    (values (%make-char-set (%srfi-14-difference bits others))
            (%make-char-set (%srfi-14-intersection bits others)))))

(define (char-set-diff+intersection cs . css)
  (%diff+intersection "char-set-diff+intersection" cs css))

(define (char-set-diff+intersection! cs1 cs2 . css)
  (%diff+intersection "char-set-diff+intersection!" cs1 (cons cs2 css)))

;;; Standard character sets: SrfiStrPrimitives's StandardSets, by index.

(define char-set:lower-case (%make-char-set (%srfi-14-standard 0)))
(define char-set:upper-case (%make-char-set (%srfi-14-standard 1)))
(define char-set:title-case (%make-char-set (%srfi-14-standard 2)))
(define char-set:letter (%make-char-set (%srfi-14-standard 3)))
(define char-set:digit (%make-char-set (%srfi-14-standard 4)))
(define char-set:letter+digit (%make-char-set (%srfi-14-standard 5)))
(define char-set:graphic (%make-char-set (%srfi-14-standard 6)))
(define char-set:printing (%make-char-set (%srfi-14-standard 7)))
(define char-set:whitespace (%make-char-set (%srfi-14-standard 8)))
(define char-set:iso-control (%make-char-set (%srfi-14-standard 9)))
(define char-set:punctuation (%make-char-set (%srfi-14-standard 10)))
(define char-set:symbol (%make-char-set (%srfi-14-standard 11)))
(define char-set:hex-digit (%make-char-set (%srfi-14-standard 12)))
(define char-set:blank (%make-char-set (%srfi-14-standard 13)))
(define char-set:ascii (%make-char-set (%srfi-14-standard 14)))
(define char-set:empty (%make-char-set %empty))
(define char-set:full (%make-char-set %full))
