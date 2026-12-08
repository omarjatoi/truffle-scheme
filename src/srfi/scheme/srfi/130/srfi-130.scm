;;; SRFI 130, Cursor-based string library: what it has that SRFI 13's kernel
;;; (13/srfi-13.scm) and 130/split.scm don't, ours (design.md D21; plan.md
;;; M15-41). Its cursors are indexes, which SRFI 130 permits ("it is useful
;;; to allow indexes and cursors to be the same thing"): a string here is an
;;; array of code points (design.md D1), so an index is as cheap as a cursor
;;; could be, and is right on any string, Latin-1 or wide. So every
;;; procedure takes indexes or cursors alike, and string-cursor? holds of an
;;; index.
;;;
;;; The searches differ from SRFI 13's in what they return: a cursor always,
;;; the end (string-index, string-skip) or the start (string-index-right,
;;; string-skip-right) when nothing matches, and the cursor after the match
;;; for the right-to-left ones. srfi.130.sld exports these under SRFI 130's
;;; names.

;;; Cursor operations

(define (string-cursor? obj)
  (and (exact-integer? obj) (>= obj 0)))

(define (%cursor who s cursor low high)
  (if (not (string? s)) (%error who "not a string" s))
  (if (not (and (exact-integer? cursor) (<= low cursor (- (string-length s) high))))
      (%error who "not a cursor of the string" cursor s))
  cursor)

(define (string-cursor-start s)
  (if (not (string? s)) (%error 'string-cursor-start "not a string" s))
  0)

(define (string-cursor-end s)
  (if (not (string? s)) (%error 'string-cursor-end "not a string" s))
  (string-length s))

;; It is an error if the cursor is the post-end cursor (next) or the start
;; cursor (prev).
(define (string-cursor-next s cursor)
  (+ (%cursor 'string-cursor-next s cursor 0 1) 1))

(define (string-cursor-prev s cursor)
  (- (%cursor 'string-cursor-prev s cursor 1 0) 1))

(define (string-cursor-forward s cursor nchars)
  (check-arg (lambda (n) (and (exact-integer? n) (>= n 0))) nchars 'string-cursor-forward)
  (+ (%cursor 'string-cursor-forward s cursor 0 nchars) nchars))

(define (string-cursor-back s cursor nchars)
  (check-arg (lambda (n) (and (exact-integer? n) (>= n 0))) nchars 'string-cursor-back)
  (- (%cursor 'string-cursor-back s cursor nchars 0) nchars))

(define (string-cursor=? cursor1 cursor2) (= cursor1 cursor2))
(define (string-cursor<? cursor1 cursor2) (< cursor1 cursor2))
(define (string-cursor>? cursor1 cursor2) (> cursor1 cursor2))
(define (string-cursor<=? cursor1 cursor2) (<= cursor1 cursor2))
(define (string-cursor>=? cursor1 cursor2) (>= cursor1 cursor2))

(define (string-cursor-diff s start end)
  (let-string-start+end (start end) 'string-cursor-diff s (list start end)
    (- end start)))

(define (string-cursor->index s cursor)
  (%cursor 'string-cursor->index s cursor 0 0))

(define (string-index->cursor s index)
  (%cursor 'string-index->cursor s index 0 0))

;;; Searching: a cursor whatever happens.

(define (%string-index/cursor s pred . start+end)
  (let-string-start+end (start end) 'string-index s start+end
    (or (string-index s pred start end) end)))

(define (%string-index-right/cursor s pred . start+end)
  (let-string-start+end (start end) 'string-index-right s start+end
    (let ((i (string-index-right s pred start end)))
      (if i (+ i 1) start))))

(define (%string-skip/cursor s pred . start+end)
  (let-string-start+end (start end) 'string-skip s start+end
    (or (string-skip s pred start end) end)))

(define (%string-skip-right/cursor s pred . start+end)
  (let-string-start+end (start end) 'string-skip-right s start+end
    (let ((i (string-skip-right s pred start end)))
      (if i (+ i 1) start))))

;;; The whole string

(define (string-for-each-cursor proc s . start+end)
  (check-arg procedure? proc 'string-for-each-cursor)
  (let-string-start+end (start end) 'string-for-each-cursor s start+end
    (let lp ((i start))
      (if (< i end) (begin (proc i) (lp (+ i 1)))))))
