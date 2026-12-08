;;; SRFI 130 string library reference implementation		-*- Scheme -*-
;;; Olin Shivers 7/2000
;;; John Cowan 4/2016
;;;
;;; Copyright (c) 1988-1994 Massachusetts Institute of Technology.
;;; Copyright (c) 1998, 1999, 2000 Olin Shivers.
;;; Copyright (c) 2016 John Cowan.
;;;   The details of the copyrights appear at the end of 13/srfi-13.scm,
;;;   which has the same notices. Short summary: BSD-style open source.

;;; truffle-scheme (design.md D21; plan.md M15-41): what SRFI 152 has that
;;; SRFI 13's kernel (13/srfi-13.scm) and 130/split.scm don't, which
;;; srfi.152.sld includes after them: from SRFI 152's portable.scm (commit
;;; 3462b35128183398d7615865790ef9e99b44f9f0), its string unfolders, whose
;;; mapper and make-final may give a character or a string and whose base may
;;; be a character, and string-segment; and the procedures it added to
;;; SRFI 13's ("useful hacks added for SRFI 152"), ours, as the sample's
;;; give the prefix from index 0 rather than from start, and an empty prefix
;;; when every character satisfies the predicate. What changed in the rest:
;;; the errors name the procedure (design.md D8); the unfolders are named
;;; %string-unfold/152 and %string-unfold-right/152, which srfi.152.sld
;;; exports as string-unfold and string-unfold-right, as the kernel has
;;; SRFI 13's under those names.

;;; The unfolders: "these aren't especially efficient, but they support the
;;; SRFI 152 extensions to the string unfolders and should be
;;; continuation-safe."

(define (%piece who what x)
  (cond ((string? x) x)
        ((char? x) (string x))
        (else (%error who (string-append what " is not a character or string") x))))

(define (%string-unfold/152 p f g seed . base+make-final)
  (check-arg procedure? p 'string-unfold)
  (check-arg procedure? f 'string-unfold)
  (check-arg procedure? g 'string-unfold)
  (let-optionals* base+make-final
                  ((base "" (or (string? base) (char? base)))
                   (make-final (lambda (x) "") (procedure? make-final)))
    (let lp ((acc (list (if (string? base) base (string base))))
             (seed seed))
      (if (p seed)
          (string-concatenate-reverse
           acc
           (%piece 'string-unfold "make-final's result" (make-final seed)))
          (let ((x (f seed)))
            (lp (cons (%piece 'string-unfold "the mapper's result" x) acc)
                (g seed)))))))

(define (%string-unfold-right/152 p f g seed . base+make-final)
  (check-arg procedure? p 'string-unfold-right)
  (check-arg procedure? f 'string-unfold-right)
  (check-arg procedure? g 'string-unfold-right)
  (let-optionals* base+make-final
                  ((base "" (or (string? base) (char? base)))
                   (make-final (lambda (x) "") (procedure? make-final)))
    (let lp ((acc (list (if (string? base) base (string base))))
             (seed seed))
      (if (p seed)
          (string-concatenate
           (cons (%piece 'string-unfold-right "make-final's result" (make-final seed))
                 acc))
          (let ((x (f seed)))
            (lp (cons (%piece 'string-unfold-right "the mapper's result" x) acc)
                (g seed)))))))

;;; Prefixes and suffixes by a predicate (not SRFI 13 procedures).

;; The end of the longest prefix of [start, end) whose characters satisfy
;; pred, and the start of the longest such suffix.
(define (%prefix-end s pred start end)
  (or (string-skip s pred start end) end))

(define (%suffix-start s pred start end)
  (let ((i (string-skip-right s pred start end)))
    (if i (+ i 1) start)))

(define (string-take-while s pred . start+end)
  (let-string-start+end (start end) 'string-take-while s start+end
    (substring s start (%prefix-end s pred start end))))

(define (string-take-while-right s pred . start+end)
  (let-string-start+end (start end) 'string-take-while-right s start+end
    (substring s (%suffix-start s pred start end) end)))

(define (string-drop-while s pred . start+end)
  (let-string-start+end (start end) 'string-drop-while s start+end
    (substring s (%prefix-end s pred start end) end)))

(define (string-drop-while-right s pred . start+end)
  (let-string-start+end (start end) 'string-drop-while-right s start+end
    (substring s start (%suffix-start s pred start end))))

(define (string-span s pred . start+end)
  (let-string-start+end (start end) 'string-span s start+end
    (let ((i (%prefix-end s pred start end)))
      (values (substring s start i) (substring s i end)))))

(define (string-break s pred . start+end)
  (let-string-start+end (start end) 'string-break s start+end
    (let ((i (or (string-index s pred start end) end)))
      (values (substring s start i) (substring s i end)))))

;;; Splitting

(define (string-segment str k)
  (check-arg string? str 'string-segment)
  (check-arg (lambda (k) (and (exact-integer? k) (> k 0))) k 'string-segment)
  (let ((len (string-length str)))
    (let loop ((start 0)
               (result '()))
      (if (= start len)
        (reverse result)
        (let ((end (min (+ start k) len)))
          (loop end (cons (substring str start end) result)))))))

;;; SRFI 152's criteria are predicates, so (srfi 152) doesn't import SRFI 14,
;;; and no value is a char-set to the kernel's procedures that take one
;;; (string-tokenize, the one that needs char-set:graphic, isn't SRFI 152's).
(define (char-set? obj) #f)
(define (char-set-contains? cs char) #f)
(define char-set:graphic #f)
