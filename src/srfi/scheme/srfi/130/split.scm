;;; SRFI 130 string library reference implementation		-*- Scheme -*-
;;; Olin Shivers 7/2000
;;; John Cowan 4/2016
;;;
;;; Copyright (c) 1988-1994 Massachusetts Institute of Technology.
;;; Copyright (c) 1998, 1999, 2000 Olin Shivers.
;;; Copyright (c) 2016 John Cowan.
;;;   The details of the copyrights appear at the end of 13/srfi-13.scm,
;;;   which has the same notices. Short summary: BSD-style open source.

;;; truffle-scheme (design.md D21; plan.md M15-41): what SRFI 130 and SRFI
;;; 152 add to SRFI 13's kernel (13/srfi-13.scm) alike, which srfi.130.sld
;;; and srfi.152.sld include after it: string-split, Shiro Kawai's, from SRFI
;;; 152's portable.scm (commit 3462b35128183398d7615865790ef9e99b44f9f0),
;;; whose code is SRFI 130's portable.scm's with indexes for cursors;
;;; string-replicate, which is the kernel's xsubstring with its to required;
;;; and string-remove, the kernel's string-delete. What changed in
;;; string-split: its errors name it (design.md D8); its start and end are
;;; parsed by the kernel's string-parse-start+end; its search is the
;;; kernel's string-contains, a Java primitive.

;;; string-split s delimiter [grammar limit start end] -> list
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;; Returns a list of the words contained in the substring of string from
;;; start (inclusive) to end (exclusive). Delimiter specifies a string
;;; whose characters are to be used as the word separator. The returned
;;; list will then have one more item than the number of non-overlapping
;;; occurrences of the delimiter in the string. If delimiter is an
;;; empty string, then the returned list contains a list of strings,
;;; each of which contains a single character.  Grammar is a symbol with
;;; the same meaning as in the string-join procedure. If it is infix,
;;; which is the default, processing is done as described above, except
;;; that an empty s produces the empty list; if it is strict-infix,
;;; an empty s signals an error. The values prefix and suffix cause a
;;; leading/trailing empty string in the result to be suppressed.
;;;
;;; If limit is a non-negative exact integer, at most that many splits
;;; occur, and the remainder of string is returned as the final element
;;; of the list (thus, the result will have at most limit+1 elements). If
;;; limit is not specified or is #f, then as many splits as possible
;;; are made. It is an error if limit is any other value.
;;;
;;; Thanks to Shiro Kawai for the following code.

(define (string-split s delimiter . args)
  (if (not (string? s)) (%error 'string-split "not a string" s))
  (if (not (string? delimiter)) (%error 'string-split "not a string" delimiter))
  (let* ((grammar (if (pair? args) (car args) 'infix))
         (limit (if (and (pair? args) (pair? (cdr args))) (cadr args) #f))
         (start+end (if (and (pair? args) (pair? (cdr args))) (cddr args) '())))
    (if (not (memq grammar '(infix strict-infix prefix suffix)))
        (%error 'string-split "grammar is not infix, strict-infix, prefix or suffix" grammar))
    (if (not (or (not limit) (and (exact-integer? limit) (>= limit 0))))
        (%error 'string-split "limit is not a non-negative exact integer or #f" limit))
    (let-string-start+end (start end) 'string-split s start+end
      (cond ((= start end)
             (if (eq? grammar 'strict-infix)
                 (%error 'string-split "an empty string cannot be split with the strict-infix grammar")
                 '()))
            ((string-null? delimiter)
             (%string-split-chars s start end limit))
            (else (%string-split s start end delimiter grammar limit))))))

(define (%string-split-chars s start end limit)
  (if (not limit)
    (map string (string->list s start end))
    (let loop ((r '()) (c start) (n 0))
      (cond ((= c end) (reverse r))
            ((>= n limit) (reverse (cons (substring s c end) r)))
            (else (loop (cons (string (string-ref s c)) r)
                        (+ c 1)
                        (+ n 1)))))))

(define (%string-split s start end delimiter grammar limit)
  (let ((dlen (string-length delimiter)))
    (define (finish r c)
      (let ((rest (substring s c end)))
        (if (and (eq? grammar 'suffix) (string-null? rest))
          (reverse r)
          (reverse (cons rest r)))))
    (define (scan r c n)
      (if (and limit (>= n limit))
        (finish r c)
        (let ((i (string-contains s delimiter c end)))
          (if i
            (let ((fragment (substring s c i)))
              (if (and (= n 0) (eq? grammar 'prefix) (string-null? fragment))
                (scan r (+ i dlen) (+ n 1))
                (scan (cons fragment r)
                      (+ i dlen)
                      (+ n 1))))
            (finish r c)))))
    (scan '() start 0)))

;;; string-replicate s from to [start end] -> string
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;; SRFI 13's xsubstring, "except that the to argument is required" (SRFI 130).

(define (string-replicate s from to . start+end)
  (%xsubstring 'string-replicate s from (cons to start+end)))

;;; string-remove pred s [start end] -> string
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;; "string-remove is identical to the string-delete procedure of SRFI 13"
;;; (SRFI 130).

(define (string-remove pred s . start+end)
  (apply string-delete pred s start+end))
