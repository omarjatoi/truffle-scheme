;; regexp.scm -- simple non-bactracking NFA implementation
;; Copyright (c) 2013-2016 Alex Shinn.  All rights reserved.
;; BSD-style license: http://synthcode.com/license.txt

;;; SRFI 115 (srfi.115.sld): chibi-scheme 0.12's lib/chibi/regexp.scm, the SRFI's sample
;;; implementation, under its notice above (BSD-3-Clause: chibi-scheme's COPYING, which
;;; tests/srfi/115's vendored licences and srfi.115.sld repeat). What changed here:
;;;
;;; - Portable R7RS where chibi's regexp.sld picks chibi's own libraries: string cursors are
;;;   indexes (regexp.sld's non-chibi definitions, below), flags are added and tested with
;;;   arithmetic rather than SRFI 33/151's bitwise operations (each flag is a power of two), and
;;;   `any` is defined here rather than imported from SRFI 1.
;;; - A posse (a set of searchers keyed by their states) is a vector indexed by the state's id,
;;;   which a regexp numbers from 0, and a list of the ids in it, rather than an `eq?` hash table
;;;   of SRFI 69: no hashing, and its searchers are visited in the order they were added, so a
;;;   match never depends on hash order. A regexp records how many states it has
;;;   (rx-num-states) to size its posses.
;;; - string-concatenate appends its strings into one string it makes, rather than applying
;;;   string-append to a list as long as the number of matches.
;;; - Where chibi's departs from the SRFI's text (its "Named Character Sets", "Character Sets"
;;;   and errata), the SRFI's: `any` and a complement are ASCII in an ASCII context ("(~ x) is
;;;   equivalent to (- any x), thus in an ASCII context the complement is always ASCII"); `nonl`
;;;   leaves out #\return too ("any character other than #\return or #\newline"); `control` is
;;;   the Unicode category C in a Unicode context ("Cc, Cf, Co, Cs or Cn") and 0-31 in an ASCII
;;;   one; `graphic` is "(or alphanumeric punctuation symbol)" and `printing` "(or graphic
;;;   whitespace)"; ASCII `whitespace` is "space, tab, line feed, form feed, and carriage
;;;   return"; `w/nocase` matches by simple case folding (char-foldcase), as char-ci=? does,
;;;   and in an ASCII context only "the 52 ASCII letters"; `grapheme` takes regional indicators
;;;   in pairs (the erratum of 2020-08-21: "(= 2 ,char-set:regional-indicator)") and is `any`
;;;   in an ASCII context, where `bog` and `eog` "always succeed".
;;; - A case-insensitive char-set is computed from its cased characters only (see char-set-ci),
;;;   so that (w/nocase (~ ...)) of a large set is cheap.
;;; - regexp-match->list has an element per submatch, #f for one that didn't match (chibi's has
;;;   two #f for each), and regexp-match-count counts the submatches by their rules, as
;;;   regexp-match-submatch numbers them. bog and eog test the characters on either side of
;;;   their position (grapheme-boundary?).
;;; - The compiler's state is a record, and each compound pattern's rule a procedure of its own,
;;;   found by the pattern's head in sre-rules (see regexp, below), rather than one procedure with a
;;;   case: the same patterns, compiled to the same states. posse-advance! follows epsilon
;;;   transitions with a stack, rather than recursing, and regexp-run compiles an SRE before
;;;   it runs it. The first two make code compiled at once cheaper to recompile; the third
;;;   keeps it out of a deoptimization cycle (see each).
;;; - The grapheme pattern's control characters are boundary.scm's (Grapheme_Cluster_Break
;;;   Control), not the `control` char-set, and its second Hangul syllable sequence starts with
;;;   an LV syllable, as TR29's "L* (V+ | LV V* | LVT) T*" does, not with a V.

;; Cursors are indexes (chibi's regexp.sld, for implementations without string cursors).
(define (string-start-arg s o)
  (if (pair? o) (string-index->cursor s (car o)) 0))
(define (string-end-arg s o)
  (if (pair? o) (string-index->cursor s (car o)) (string-length s)))
(define string-cursor? integer?)
(define string-cursor=? =)
(define string-cursor<? <)
(define string-cursor<=? <=)
(define string-cursor>? >)
(define string-cursor>=? >=)
(define string-cursor-ref string-ref)
(define (string-cursor-next s i) (+ i 1))
(define (string-cursor-prev s i) (- i 1))
(define substring-cursor substring)
(define (string-cursor->index str off) off)
(define (string-index->cursor str i) i)
(define (string-concatenate ls)
  (let* ((len (let lp ((ls ls) (n 0)) (if (null? ls) n (lp (cdr ls) (+ n (string-length (car ls)))))))
         (res (make-string len)))
    (let lp ((ls ls) (at 0))
      (if (null? ls)
          res
          (begin (string-copy! res at (car ls))
                 (lp (cdr ls) (+ at (string-length (car ls)))))))))
(define (string-concatenate-reverse ls)
  (string-concatenate (reverse ls)))

(define (any pred ls)
  (and (pair? ls) (or (pred (car ls)) (any pred (cdr ls)))))

;;; An rx represents a start state and meta-info such as the number
;;; and names of submatches.
(define-record-type Rx
  (make-rx start-state num-matches num-save-indexes non-greedy-indexes
           match-rules match-names sre num-states)
  regexp?
  (start-state rx-start-state rx-start-state-set!)
  (num-matches rx-num-matches rx-num-matches-set!)
  (num-save-indexes rx-num-save-indexes rx-num-save-indexes-set!)
  (non-greedy-indexes rx-non-greedy-indexes rx-non-greedy-indexes-set!)
  (match-rules rx-rules rx-rules-set!)
  (match-names rx-names rx-names-set!)
  (sre regexp->sre)
  ;; How many states it has, numbered from 0 (state-id): the size of its posses.
  (num-states rx-num-states))

;; Syntactic sugar.
(define-syntax rx
  (syntax-rules ()
    ((rx sre ...)
     (regexp `(: sre ...)))))

;;; A state is a single nfa state with transition rules.
(define-record-type State
  (%make-state accept? chars match match-rule next1 next2 id)
  state?
  ;; A boolean indicating if this is an accepting state.
  (accept? state-accept? state-accept?-set!)
  ;; A char or char-set indicating when we can transition.
  ;; Alternately, #f indicates an epsilon transition, while a
  ;; procedure is a guarded epsilon transition which advances
  ;; only if the procedure returns a true value.  The signature
  ;; is of the form (proc str i ch start end matches).
  (chars state-chars state-chars-set!)
  ;; A single integer indicating the match position to record.
  (match state-match state-match-set!)
  ;; The rule for merging ambiguous matches.  Can be any of: left,
  ;; right, (list i j).  Posix semantics are equivalent to using left
  ;; for the beginning of a submatch and right for the end.  List is
  ;; used to capture a list of submatch data in the current match.
  (match-rule state-match-rule state-match-rule-set!)
  ;; The destination if the char match succeeds.
  (next1 state-next1 state-next1-set!)
  ;; An optional additional transition used for forking to two states.
  (next2 state-next2 state-next2-set!)
  ;; A unique (per regexp) id for debugging.
  (id state-id))

(define (make-state accept? chars match match-rule next1 next2 id)
  (if (and next1 (not (state? next1)))
      (error "expected a state" next1))
  (if (and next2 (not (state? next2)))
      (error "expected a state" next2))
  (%make-state accept? chars match match-rule next1 next2 id))

(define ~none 0)
(define ~ci? 1)
(define ~ascii? 2)
(define ~nocapture? 4)

;; Each flag is a power of two, and a set of them their sum.
(define (flag-set? flags i) (odd? (quotient flags i)))
(define (flag-join a b) (if (and b (not (flag-set? a b))) (+ a b) a))
(define (flag-clear a b) (if (flag-set? a b) (- a b) a))

;; cset with every character that matches one of its characters case-insensitively: in a Unicode
;; context, every character whose simple case folding is that of one of cset's (as char-ci=?
;; compares them); in an ASCII context, the other case of each ASCII letter. Only cset's cased
;; characters have others (get-char-set:cased, which holds every character char-foldcase,
;; char-upcase or char-downcase changes), so a large set costs no more than its cased part.
(define (char-set-ci cset flags)
  (if (flag-set? flags ~ascii?)
      (char-set-union
       cset
       (list->char-set
        (char-set-fold (lambda (ch res) (cons (char-upcase ch) (cons (char-downcase ch) res)))
                       '()
                       (char-set-intersection cset %char-set:letter))))
      (char-set-union
       cset
       (list->char-set
        (char-set-fold (lambda (ch res) (append (case-variants ch) res))
                       '()
                       (char-set-intersection cset (get-char-set:cased)))))))

;; The characters whose simple case folding is ch's: its folding, that folding's upper and lower
;; case, and those of the few characters neither gives (the Kelvin sign, long s, the title-case
;; digraphs, ...).
(define (case-variants ch)
  (let ((f (char-foldcase ch)))
    (let lp ((ls (get-unusual-cased)) (res (list ch f (char-upcase f) (char-downcase f))))
      (cond ((null? ls) res)
            ((eqv? f (cdar ls)) (lp (cdr ls) (cons (caar ls) res)))
            (else (lp (cdr ls) res))))))

;; The cased characters that are none of their folding, its upper case and its lower case, each
;; with its folding: computed once, when first asked for.
(define get-unusual-cased
  (let ((unusual #f))
    (lambda ()
      (if (not unusual)
          (set! unusual
                (char-set-fold
                 (lambda (ch res)
                   (let ((f (char-foldcase ch)))
                     (if (or (eqv? ch f) (eqv? ch (char-upcase f)) (eqv? ch (char-downcase f)))
                         res
                         (cons (cons ch f) res))))
                 '()
                 (get-char-set:cased))))
      unusual)))

(define (make-char-state ch flags next id)
  (if (flag-set? flags ~ci?)
      (let ((cset (cond ((char? ch) (char-set-ci (char-set ch) flags))
                        ((char-set? ch) (char-set-ci ch flags))
                        (else ch))))
        (make-state #f cset #f #f next #f id))
      (make-state #f ch #f #f next #f id)))
(define (make-fork-state next1 next2 id)
  (make-state #f #f #f #f next1 next2 id))
(define (make-epsilon-state next id)
  (make-fork-state next #f id))
(define (make-accept-state id)
  (make-state #t #f #f #f #f #f id))

;; A record holding the current match data - essentially a wrapper
;; around a vector, plus a reference to the RX for meta-info.
(define-record-type Regexp-Match
  (%make-regexp-match matches rx string)
  regexp-match?
  (matches regexp-match-matches regexp-match-matches-set!)
  (rx regexp-match-rx)
  (string regexp-match-string))

(define (regexp-match-rules md)
  (rx-rules (regexp-match-rx md)))
(define (regexp-match-names md)
  (rx-names (regexp-match-rx md)))
(define (make-regexp-match len rx str)
  (%make-regexp-match (make-vector len #f) rx str))
(define (make-regexp-match-for-rx rx str)
  (make-regexp-match (rx-num-save-indexes rx) rx str))
(define (regexp-match-count md)
  (- (vector-length (regexp-match-rules md)) 1))

(define (regexp-match-name-offset md name)
  (let lp ((ls (regexp-match-names md)) (first #f))
    (cond
     ((null? ls) (or first (error "unknown match name" md name)))
     ((eq? name (caar ls))
      (if (regexp-match-submatch-start+end md (cdar ls))
          (cdar ls)
          (lp (cdr ls) (or first (cdar ls)))))
     (else (lp (cdr ls) first)))))

(define (regexp-match-ref md n)
  (vector-ref (regexp-match-matches md)
              (if (integer? n)
                  n
                  (regexp-match-name-offset md n))))

(define (regexp-match-set! md n val)
  (vector-set! (regexp-match-matches md) n val))

(define (copy-regexp-match md)
  (let* ((src (regexp-match-matches md))
         (len (vector-length src))
         (dst (make-vector len #f)))
    (do ((i 0 (+ i 1)))
        ((= i len)
         (%make-regexp-match dst (regexp-match-rx md) (regexp-match-string md)))
      (vector-set! dst i (vector-ref src i)))))

;;> Returns the matching result for the given named or indexed
;;> submatch \var{n}, possibly as a list for a submatch-list, or
;;> \scheme{#f} if not matched.

(define (regexp-match-submatch/list md n)
  (let ((n (if (integer? n) n (regexp-match-name-offset md n))))
    (cond
     ((>= n (vector-length (regexp-match-rules md)))
      #f)
     (else
      (let ((rule (vector-ref (regexp-match-rules md) n)))
        (cond
         ((pair? rule)
          (let ((start (regexp-match-ref md (car rule)))
                (end (regexp-match-ref md (cdr rule)))
                (str (regexp-match-string md)))
            (and start end (substring-cursor str start end))))
         (else
          (let ((res (regexp-match-ref md rule)))
            (if (pair? res)
                (reverse res)
                res)))))))))

;;> Returns the matching substring for the given named or indexed
;;> submatch \var{n}, or \scheme{#f} if not matched.

(define (regexp-match-submatch md n)
  (let ((res (regexp-match-submatch/list md n)))
    (if (pair? res) (car res) res)))

(define (regexp-match-submatch-start+end md n)
  (let ((n (if (integer? n) n (regexp-match-name-offset md n))))
    (and (< n (vector-length (regexp-match-rules md)))
         (let ((rule (vector-ref (regexp-match-rules md) n)))
           (if (pair? rule)
               (let ((start (regexp-match-ref md (car rule)))
                     (end (regexp-match-ref md (cdr rule)))
                     (str (regexp-match-string md)))
                 (and start end
                      (cons (string-cursor->index str start)
                            (string-cursor->index str end))))
               #f)))))

;;> Returns the start index for the given named or indexed submatch
;;> \var{n}, or \scheme{#f} if not matched.

(define (regexp-match-submatch-start md n)
  (cond ((regexp-match-submatch-start+end md n) => car) (else #f)))

;;> Returns the end index for the given named or indexed submatch
;;> \var{n}, or \scheme{#f} if not matched.

(define (regexp-match-submatch-end md n)
  (cond ((regexp-match-submatch-start+end md n) => cdr) (else #f)))

(define (regexp-match-convert recurse? md str)
  (cond
   ((vector? md)
    (let lp ((i 0) (res '()))
      (cond
       ((>= i (vector-length md))
        (reverse res))
       ((string-cursor? (vector-ref md i))
        (lp (+ i 2)
            (cons (substring-cursor str
                                    (vector-ref md i)
                                    (vector-ref md (+ i 1)))
                  res)))
       (else
        (lp (+ i 1)
            (cons (regexp-match-convert recurse? (vector-ref md i) str)
                  res))))))
   ((list? md)
    (if recurse?
        (map (lambda (x) (regexp-match-convert recurse? x str)) (reverse md))
        (regexp-match-convert recurse? (car md) str)))
   ((and (pair? md) (string-cursor? (car md)) (string-cursor? (cdr md)))
    (substring-cursor str (car md) (cdr md)))
   ((regexp-match? md)
    (regexp-match-convert
     recurse? (regexp-match-matches md) (regexp-match-string md)))
   (else
    md)))

;;> Convert an regexp-match result to a list of submatches, beginning
;;> with the full match, using \scheme{#f} for unmatched submatches.

(define (regexp-match->list md)
  (let lp ((n (regexp-match-count md)) (res '()))
    (if (< n 0)
        res
        (lp (- n 1) (cons (regexp-match-submatch md n) res)))))

;;> Convert an regexp-match result to a forest of submatches, beginning
;;> with the full match, using \scheme{#f} for unmatched submatches.

(define (regexp-match->sexp md)
  (regexp-match-convert #t md #f))

;; Collect results from a list match.
(define (match-collect md spec)
  (define (match-extract md n)
    (let* ((vec (regexp-match-matches md))
           (rules (regexp-match-rules md))
           (n-rule (vector-ref rules n))
           (rule (vector-ref rules n-rule)))
      (if (pair? rule)
          (let ((start (regexp-match-ref md (car rule)))
                (end (regexp-match-ref md (cdr rule))))
            (and start end (cons start end)))
          (regexp-match-ref md rule))))
  (let ((end (cadr spec))
        (vec (regexp-match-matches md)))
    (let lp ((i (+ 1 (car spec)))
             (ls '()))
      (if (>= i end)
          (reverse ls)
          (lp (+ i 1) (cons (match-extract md i) ls))))))

;; A searcher represents a single rx state and match information.
(define-record-type Searcher
  (make-searcher state matches)
  searcher?
  (state searcher-state searcher-state-set!)
  (matches searcher-matches searcher-matches-set!))

;; Merge two regexp-matches, preferring the leftmost-longest of their
;; matches, or shortest for non-greedy matches.
(define (regexp-match>=? m1 m2)
  (let ((non-greedy-indexes (rx-non-greedy-indexes (regexp-match-rx m1)))
        (end (- (vector-length (regexp-match-matches m1)) 1)))
    (let lp ((i 0))
      (cond
       ((>= i end)
        #t)
       ((and (eqv? (regexp-match-ref m1 i)
                   (regexp-match-ref m2 i))
             (eqv? (regexp-match-ref m1 (+ i 1))
                   (regexp-match-ref m2 (+ i 1))))
        (lp (+ i 2)))
       (else
        (not
         (and (string-cursor? (regexp-match-ref m2 i))
              (or (not (string-cursor? (regexp-match-ref m1 i)))
                  (string-cursor<? (regexp-match-ref m2 i)
                                   (regexp-match-ref m1 i))
                  ;; sanity check for incompletely advanced epsilons
                  (and (string-cursor? (regexp-match-ref m1 (+ i 1)))
                       (string-cursor<? (regexp-match-ref m1 (+ i 1))
                                        (regexp-match-ref m1 i)))
                  ((if (memq (+ i 1) non-greedy-indexes) not values)
                   (and
                    (string-cursor=? (regexp-match-ref m2 i)
                                     (regexp-match-ref m1 i))
                    (or (not (string-cursor? (regexp-match-ref m2 (+ i 1))))
                        (and (string-cursor? (regexp-match-ref m1 (+ i 1)))
                             (string-cursor>?
                              (regexp-match-ref m2 (+ i 1))
                              (regexp-match-ref m1 (+ i 1)))))))))))))))

(define (regexp-match-max m1 m2)
  (if (regexp-match>=? m1 m2) m1 m2))

;; Merge match data from sr2 into sr1, preferring the leftmost-longest
;; match in the event of a conflict.
(define (searcher-merge! sr1 sr2)
  (let ((m (regexp-match-max (searcher-matches sr1) (searcher-matches sr2))))
    (if (not (eq? m (searcher-matches sr1)))
        (searcher-matches-set! sr1 (copy-regexp-match m)))))

(define (searcher>=? sr1 sr2)
  (or (not (searcher? sr2))
      (regexp-match>=? (searcher-matches sr1) (searcher-matches sr2))))

(define (searcher-start-match sr)
  (regexp-match-ref (searcher-matches sr) 0))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; A posse is a group of searchers.

;; Here a vector of searchers indexed by their states' ids, of a regexp of size states, and the
;; list of the ids it holds, the last added first (chibi's is an eq? hash table of SRFI 69).
(define-record-type Posse
  (%make-posse searchers ids)
  posse?
  (searchers posse-searchers)
  (ids posse-ids posse-ids-set!))

(define (make-posse size)
  (%make-posse (make-vector size #f) '()))

(define (posse-empty? posse) (null? (posse-ids posse)))

(define (posse-ref posse sr)
  (vector-ref (posse-searchers posse) (state-id (searcher-state sr))))
(define (posse-add! posse sr)
  (let ((id (state-id (searcher-state sr))))
    (if (not (vector-ref (posse-searchers posse) id))
        (posse-ids-set! posse (cons id (posse-ids posse))))
    (vector-set! (posse-searchers posse) id sr)))
(define (posse-clear! posse)
  (let ((searchers (posse-searchers posse)))
    (let lp ((ids (posse-ids posse)))
      (cond ((pair? ids)
             (vector-set! searchers (car ids) #f)
             (lp (cdr ids)))))
    (posse-ids-set! posse '())))
;; In the order the searchers were added.
(define (posse-for-each proc posse)
  (let ((searchers (posse-searchers posse)))
    (for-each (lambda (id) (proc (vector-ref searchers id))) (reverse (posse-ids posse)))))
(define (posse-every pred posse)
  (let ((searchers (posse-searchers posse)))
    (let lp ((ids (posse-ids posse)))
      (or (null? ids) (and (pred (vector-ref searchers (car ids))) (lp (cdr ids)))))))

(define (posse->list posse)
  (let ((searchers (posse-searchers posse)))
    (map (lambda (id) (vector-ref searchers id)) (reverse (posse-ids posse)))))

(define (make-start-searcher rx str)
  (make-searcher (rx-start-state rx) (make-regexp-match-for-rx rx str)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Execution

;; The intermediate state of a regexp search. Differs from a match in that a
;; match has not necessarily occurred, and includes additional information
;; needed to resume searching.

(define-record-type Regexp-State
  (%make-regexp-state searchers accept string)
  regexp-state?
  (searchers regexp-state-searchers regexp-state-searchers-set!)
  (accept regexp-state-accept regexp-state-accept-set!)
  (string regexp-state-string regexp-state-string-set!))

(define (make-regexp-state . o)
  (let ((searchers (if (pair? o) (car o) (make-posse 0)))
        (accept (and (pair? o) (pair? (cdr o)) (cadr o))))
    (%make-regexp-state searchers accept #f)))

(define (regexp-state-matches state)
  (cond ((regexp-state-accept state) => searcher-matches)
        (else #f)))

;; A transition which doesn't advance the index.

(define (epsilon-state? st)
  (or (not (state-chars st))
      (procedure? (state-chars st))))

;; Match the state against a char and index.

(define (state-matches? st str i ch start end matches)
  (let ((matcher (state-chars st)))
    (cond
     ((char? matcher)
      (eqv? matcher ch))
     ((char-set? matcher)
      (char-set-contains? matcher ch))
     ((pair? matcher)
      (and (char<=? (car matcher) ch) (char<=? ch (cdr matcher))))
     ((procedure? matcher)
      (matcher str i ch start end matches))
     ((not matcher))
     (else
      (error "unknown state matcher" (state-chars st))))))

;; Advance epsilons together - if the State is newly added to the
;; group and is an epsilon state, recursively add the transition.

;; Here the epsilon transitions are followed with a stack of the searchers still to advance,
;; next1's before next2's as chibi's recursion follows them, so that the JIT doesn't inline a
;; recursion into itself.
(define (posse-advance! new seen state sr str i start end)
  (let lp ((stack (list sr)))
    (if (pair? stack)
        (lp (searcher-advance! (car stack) (cdr stack) new seen state str i start end)))))

;; Advances sr, and returns stack with the searchers its epsilon transitions lead to on top.
(define (searcher-advance! sr stack new seen state str i start end)
    (let ((st (searcher-state sr)))
      ;; Update match data.
      (cond
       ((state-match st)
        (let* ((index (state-match st))
               (matches (searcher-matches sr))
               (before (copy-regexp-match matches)))
          (cond
           ((pair? index)
            ;; Submatch list, accumulate and push.
            (let* ((prev (regexp-match-ref matches (car index)))
                   (new (cons (match-collect matches (cdr index))
                              (if (pair? prev) prev '()))))
              (regexp-match-set! matches (car index) new)))
           ((not (and (eq? 'non-greedy-left (state-match-rule st))
                      (regexp-match-ref matches index)
                      (string-cursor>=? (regexp-match-ref matches index)
                                        (regexp-match-ref matches (- index 1)))))
            (regexp-match-set! matches index i))))))
      ;; Follow transitions.
      (cond
       ((state-accept? st)
        (cond
         ((searcher>=? sr (regexp-state-accept state))
          (regexp-state-accept-set! state sr)
          (regexp-state-string-set! state str)))
        stack)
       ((posse-ref seen sr)
        => (lambda (sr-prev) (searcher-merge! sr-prev sr) stack))
       ((epsilon-state? st)
        (let ((ch (and (string-cursor<? i end) (string-cursor-ref str i))))
          ;; Epsilon transition.  If there is a procedure matcher,
          ;; it's a guarded epsilon and needs to be checked.
          (cond
           ((state-matches? st str i ch start end (searcher-matches sr))
            (posse-add! seen sr)
            (let* ((next1 (state-next1 st))
                   (next2 (state-next2 st))
                   (stack (if next2
                              (cons (make-searcher next2 (copy-regexp-match (searcher-matches sr)))
                                    stack)
                              stack)))
              (cond
               (next1
                (searcher-state-set! sr next1)
                (cons (make-searcher next1 (copy-regexp-match (searcher-matches sr))) stack))
               (else stack))))
           (else stack))))
       ;; Non-special, non-epsilon searcher, add to posse.
       ((posse-ref new sr)
        ;; Merge regexp-match for existing searcher.
        => (lambda (sr-prev) (searcher-merge! sr-prev sr) stack))
       (else
        ;; Add new searcher.
        (posse-add! new sr)
        stack))))

;;> Advances the search until an optimal match is found or the end of the string
;;> is reached, and returns the resulting regexp state.
(define (regexp-advance! search? init? rx str start end . o)
  (let* ((rx (regexp rx))
         (state (if (pair? o) (car o) (make-regexp-state)))
         (size (rx-num-states rx))
         (epsilons (make-posse size)))
    (let lp ((i start)
             (searchers1 (make-posse size))
             (searchers2 (make-posse size)))
      ;; Advance initial epsilons once from the first index, or every
      ;; time when searching.
      (cond
       ((or search? (and init? (string-cursor=? i start)))
        (posse-advance! searchers1 epsilons state (make-start-searcher rx str)
                        str i start end)
        (posse-clear! epsilons)))
      (cond
       ((or (string-cursor>=? i end)
            (and search?
                 (searcher? (regexp-state-accept state))
                 (let ((accept-start (searcher-start-match (regexp-state-accept state))))
                   (posse-every
                    (lambda (searcher)
                      (string-cursor>? (searcher-start-match searcher)
                                       accept-start))
                    searchers1)))
            (and (not search?)
                 (posse-empty? searchers1)))
        ;; Terminate when the string is done or there are no more searchers or
        ;; we've found an accept state which started before any pending matches.
        ;; If we terminate prematurely and are not searching, return false.
        (regexp-state-searchers-set! state searchers1)
        state)
       (else
        ;; Otherwise advance normally from searchers1, storing the new state in
        ;; searchers2, and recurse swapping the two (to reduce garbage).
        (let ((ch (string-cursor-ref str i))
              (i2 (string-cursor-next str i)))
          (posse-for-each
           (lambda (sr)
             (cond
              ((state-matches? (searcher-state sr) str i ch
                               start end (searcher-matches sr))
               (searcher-state-set! sr (state-next1 (searcher-state sr)))
               ;; Epsilons are considered at the next position.
               (posse-advance! searchers2 epsilons state sr str i2 start end)
               (posse-clear! epsilons))))
           searchers1)
          (posse-clear! searchers1)
          (lp i2 searchers2 searchers1)))))))

;; Run so long as there is more to match.

(define (regexp-run-offsets search? rx str start end)
  (let ((state (regexp-advance! search? #t rx str start end)))
    (and (searcher? (regexp-state-accept state))
         (let ((matches (searcher-matches (regexp-state-accept state))))
           (and (or search? (string-cursor>=? (regexp-match-ref matches 1) end))
                matches)))))

;; Wrapper to determine start and end offsets.

;; Here the SRE is compiled before regexp-run-offsets is called, so that it and regexp-advance!
;; are always passed a regexp: an SRE's Java type changing from one call to the next, compiled
;; at once, made a compiled regexp-advance! deoptimize at the same place each time it was compiled
;; until the JIT gave up (docs/design.md, "An argument profile only compiled code meets can
;; cycle").
(define (regexp-run search? rx str . o)
  (let ((start (string-start-arg str o))
        (end (string-end-arg str (if (pair? o) (cdr o) o))))
    (regexp-run-offsets search? (regexp rx) str start end)))

;;> Match the given regexp or SRE against the entire string and return
;;> the match data on success.  Returns \scheme{#f} on failure.

(define (regexp-matches rx str . o)
  (apply regexp-run #f rx str o))

;;> Match the given regexp or SRE against the entire string and return
;;> the \scheme{#t} on success.  Returns \scheme{#f} on failure.

(define (regexp-matches? rx str . o)
  (and (apply regexp-matches rx str o) #t))

;;> Search for the given regexp or SRE within string and return
;;> the match data on success.  Returns \scheme{#f} on failure.

(define (regexp-search rx str . o)
  (apply regexp-run #t rx str o))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Compiling

(define (parse-flags ls)
  (define (symbol->flag s)
    (case s ((i ci case-insensitive) ~ci?) (else ~none)))
  (let lp ((ls ls) (res ~none))
    (if (not (pair? ls))
        res
        (lp (cdr ls) (flag-join res (symbol->flag (car ls)))))))

;; The named char-sets the SRFI defines by others ("Named Character Sets"), and those of an ASCII
;; context (%char-set:..., srfi.115.sld) that aren't the Unicode set's ASCII characters.
(define char-set:nonl
  (char-set-difference char-set:full (char-set #\newline #\return)))
(define char-set:graphic*
  (char-set-union char-set:letter+digit char-set:punctuation char-set:symbol))
(define char-set:printing*
  (char-set-union char-set:graphic* char-set:whitespace))
;; Category C: neither L, M, N, P, S (SRFI 14's char-set:graphic) nor Z (char-set:whitespace's
;; characters but the control characters it has).
(define char-set:control
  (char-set-union (char-set-complement (char-set-union char-set:graphic char-set:whitespace))
                  char-set:iso-control))
(define %char-set:graphic*
  (char-set-intersection char-set:ascii char-set:graphic*))
(define %char-set:printing*
  (char-set-intersection char-set:ascii char-set:printing*))
(define %char-set:whitespace* (string->char-set " \t\n\x0C;\r"))
(define %char-set:control (ucs-range->char-set 0 32))
(define char-set:word-constituent
  (char-set-union char-set:letter char-set:digit (char-set #\_)))
(define %char-set:word-constituent
  (char-set-union %char-set:letter %char-set:digit (char-set #\_)))
(define (char-word-constituent? ch)
  (char-set-contains? char-set:word-constituent ch))
(define get-char-set:cased
  (let ((char-set:cased #f))
    (lambda ()
      (if (not char-set:cased)
          (set! char-set:cased
                (char-set-union char-set:upper-case
                                char-set:lower-case
                                char-set:title-case)))
      char-set:cased)))

(define (match/bos str i ch start end matches)
  (string-cursor=? i start))
(define (match/eos str i ch start end matches)
  (string-cursor>=? i end))
(define (match/bol str i ch start end matches)
  (or (string-cursor=? i start)
      (eqv? #\newline (string-cursor-ref str (string-cursor-prev str i)))))
(define (match/eol str i ch start end matches)
  (or (string-cursor>=? i end)
      (eqv? #\newline (string-cursor-ref str i))))
(define (match/bow str i ch start end matches)
  (and (string-cursor<? i end)
       (or (string-cursor=? i start)
           (not (char-word-constituent?
                 (string-cursor-ref str (string-cursor-prev str i)))))
       (char-word-constituent? ch)))
(define (match/eow str i ch start end matches)
  (and (or (string-cursor>=? i end)
           (not (char-word-constituent? ch)))
       (string-cursor>? i start)
       (char-word-constituent?
        (string-cursor-ref str (string-cursor-prev str i)))))
(define (match/nwb str i ch start end matches)
  (and (not (match/bow str i ch start end matches))
       (not (match/eow str i ch start end matches))))
(define (match/bog str i ch start end matches)
  (and (string-cursor<? i end) (grapheme-boundary? str i start end)))
(define (match/eog str i ch start end matches)
  (and (string-cursor>? i start) (grapheme-boundary? str i start end)))

;; Whether i is between two grapheme clusters: at start or end (the SRFI: "The string is assumed
;; to contain non-combining codepoints immediately before the start and after the end"), or
;; between two characters the grapheme pattern doesn't join (TR29's rules it has: CR LF, an
;; Extend or SpacingMark after anything but a control, Hangul syllable sequences, regional
;; indicators in pairs). Here, not chibi's search for a grapheme from i, which found no boundary
;; before a cluster of more than one character.
(define (grapheme-boundary? str i start end)
  (or (string-cursor=? i start)
      (string-cursor>=? i end)
      (let ((p (string-cursor-ref str (string-cursor-prev str i)))
            (c (string-cursor-ref str i)))
        (define (in? cs ch) (char-set-contains? cs ch))
        (not (cond
              ((eqv? p #\return) (eqv? c #\newline))
              ((or (eqv? p #\newline) (in? char-set:grapheme-control p)) #f)
              ((in? char-set:extend-or-spacing-mark c) #t)
              ((in? char-set:hangul-l p)
               (or (in? char-set:hangul-l c) (in? char-set:hangul-v c)
                   (in? char-set:hangul-lv c) (in? char-set:hangul-lvt c)))
              ((or (in? char-set:hangul-lv p) (in? char-set:hangul-v p))
               (or (in? char-set:hangul-v c) (in? char-set:hangul-t c)))
              ((or (in? char-set:hangul-lvt p) (in? char-set:hangul-t p))
               (in? char-set:hangul-t c))
              ((and (in? char-set:regional-indicator p) (in? char-set:regional-indicator c))
               ;; Joined if an odd number of regional indicators ends at p.
               (let lp ((j (string-cursor-prev str i)) (odd #t))
                 (if (and (string-cursor>? j start)
                          (in? char-set:regional-indicator
                               (string-cursor-ref str (string-cursor-prev str j))))
                     (lp (string-cursor-prev str j) (not odd))
                     odd)))
              (else #f))))))

(define (match/look-ahead sres)
  (let ((rx (regexp `(seq bos ,@sres))))
    (lambda (str i ch start end matches)
      (and (regexp-run-offsets #t rx str i end)
           #t))))

(define (match/look-behind sres)
  (let ((rx (regexp `(seq ,@sres eos))))
    (lambda (str i ch start end matches)
      (and (regexp-run-offsets #t rx str start i)
           #t))))

(define (match/neg-look-ahead sres)
  (let ((rx (regexp `(seq bos ,@sres))))
    (lambda (str i ch start end matches)
      (not (regexp-run-offsets #t rx str i end)))))

(define (match/neg-look-behind sres)
  (let ((rx (regexp `(seq ,@sres eos))))
    (lambda (str i ch start end matches)
      (not (regexp-run-offsets #t rx str start i)))))

(define (lookup-char-set name flags)
  (cond
   ((flag-set? flags ~ascii?)
    (case name
      ((any) char-set:ascii)
      ((nonl) (char-set-intersection char-set:ascii char-set:nonl))
      ((lower-case lower)
       (if (flag-set? flags ~ci?) %char-set:letter %char-set:lower-case))
      ((upper-case upper)
       (if (flag-set? flags ~ci?) %char-set:letter %char-set:upper-case))
      ((title-case title)
       (if (flag-set? flags ~ci?) %char-set:letter (char-set)))
      ((alphabetic alpha) %char-set:letter)
      ((numeric num digit) %char-set:digit)
      ((alphanumeric alphanum alnum) %char-set:letter+digit)
      ((punctuation punct) %char-set:punctuation)
      ((symbol) %char-set:symbol)
      ((graphic graph) %char-set:graphic*)
      ((word-constituent) %char-set:word-constituent)
      ((whitespace white space) %char-set:whitespace*)
      ((printing print) %char-set:printing*)
      ((control cntrl) %char-set:control)
      ((hex-digit xdigit hex) char-set:hex-digit)
      ((ascii) char-set:ascii)
      (else #f)))
   (else
    (case name
      ((any) char-set:full)
      ((nonl) char-set:nonl)
      ((lower-case lower)
       (if (flag-set? flags ~ci?) (get-char-set:cased) char-set:lower-case))
      ((upper-case upper)
       (if (flag-set? flags ~ci?) (get-char-set:cased) char-set:upper-case))
      ((title-case title)
       (if (flag-set? flags ~ci?) (get-char-set:cased) char-set:title-case))
      ((alphabetic alpha) char-set:letter)
      ((numeric num digit) char-set:digit)
      ((alphanumeric alphanum alnum) char-set:letter+digit)
      ((punctuation punct) char-set:punctuation)
      ((symbol) char-set:symbol)
      ((graphic graph) char-set:graphic*)
      ((word-constituent) char-set:word-constituent)
      ((whitespace white space) char-set:whitespace)
      ((printing print) char-set:printing*)
      ((control cntrl) char-set:control)
      ((hex-digit xdigit hex) char-set:hex-digit)
      ((ascii) char-set:ascii)
      (else #f)))))

(define (sre-flatten-ranges orig-ls)
  (let lp ((ls orig-ls) (res '()))
    (cond
     ((null? ls)
      (reverse res))
     ((string? (car ls))
      (lp (append (string->list (car ls)) (cdr ls)) res))
     ((null? (cdr ls))
      (error "unbalanced cset / range" orig-ls))
     ((string? (cadr ls))
      (lp (cons (car ls) (append (string->list (cadr ls)) (cddr ls))) res))
     (else
      (lp (cddr ls) (cons (cons (car ls) (cadr ls)) res))))))

(define (every pred ls)
  (or (null? ls) (and (pred (car ls)) (every pred (cdr ls)))))

(define (char-set-sre? sre)
  (or (char? sre)
      (and (string? sre) (= 1 (string-length sre)))
      (lookup-char-set sre ~none)
      (and (pair? sre)
           (or (string? (car sre))
               (memq (car sre)
                     '(char-set / char-range & and ~ complement - difference))
               (and (memq (car sre)
                          '(|\|| or w/case w/nocase w/unicode w/ascii))
                    (every char-set-sre? (cdr sre)))))))

(define (non-greedy-sre? sre)
  (and (pair? sre)
       (or (memq (car sre) '(?? *? **? non-greedy-optional
                             non-greedy-zero-or-more non-greedy-repeated))
           (and (memq (car sre) '(: seq w/case w/nocase w/unicode w/ascii))
                (non-greedy-sre? (car (reverse sre))))
           (and (eq? (car sre) 'or)
                (any non-greedy-sre? (cdr sre))))))

(define (valid-sre? x)
  (guard (exn (else #f)) (regexp x) #t))

(define (sre->char-set sre . o)
  (let ((flags (if (pair? o) (car o) ~none)))
    (define (->cs sre) (sre->char-set sre flags))
    (define (maybe-ci sre)
      (if (flag-set? flags ~ci?) (char-set-ci sre flags) sre))
    (cond
     ((lookup-char-set sre flags))
     ((char-set? sre) (maybe-ci sre))
     ((char? sre) (maybe-ci (char-set sre)))
     ((string? sre)
      (if (= 1 (string-length sre))
          (maybe-ci (string->char-set sre))
          (error "only single char strings can be char-sets")))
     ((pair? sre)
      (if (string? (car sre))
          (maybe-ci (string->char-set (car sre)))
          (case (car sre)
            ((char-set) (if (null? (cddr sre))
                            (maybe-ci (string->char-set (cadr sre)))
                            (error "(char-set) takes only one char-set" sre)))
            ((/ char-range)
             (->cs
              `(or ,@(map (lambda (x)
                            (ucs-range->char-set
                             (char->integer (car x))
                             (+ 1 (char->integer (cdr x)))))
                          (sre-flatten-ranges (cdr sre))))))
            ((& and) (apply char-set-intersection (->cs 'any) (map ->cs (cdr sre))))
            ((|\|| or) (apply char-set-union (map ->cs (cdr sre))))
            ((~ complement) (char-set-difference (->cs 'any) (->cs `(or ,@(cdr sre)))))
            ((- difference) (char-set-difference (->cs (cadr sre))
                                                 (->cs `(or ,@(cddr sre)))))
            ((w/case) (if (null? (cddr sre))
                          (sre->char-set (cadr sre) (flag-clear flags ~ci?))
                          (error "w/case takes only one char-set" sre)))
            ((w/nocase) (if (null? (cddr sre))
                            (sre->char-set (cadr sre) (flag-join flags ~ci?))
                            (error "w/nocase takes only one char-set" sre)))
            ((w/ascii) (if (null? (cddr sre))
                           (sre->char-set (cadr sre) (flag-join flags ~ascii?))
                           (error "w/ascii takes only one char-set" sre)))
            ((w/unicode) (if (null? (cddr sre))
                             (sre->char-set (cadr sre) (flag-clear flags ~ascii?))
                             (error "w/unicode takes only one char-set" sre)))
            (else (error "invalid sre char-set" sre)))))
     (else (error "invalid sre char-set" sre)))))

(define (char-set->sre cset)
  (list (char-set->string cset)))

(define (strip-submatches sre)
  (if (pair? sre)
      (case (car sre)
        (($ submatch) (strip-submatches (cons ': (cdr sre))))
        ((-> => submatch-named) (strip-submatches (cons ': (cddr sre))))
        (else (cons (strip-submatches (car sre))
                    (strip-submatches (cdr sre)))))
      sre))

(define (sre-expand-reps from to sre)
  (let ((sre0 (strip-submatches sre)))
    (let lp ((i 0) (res '(:)))
      (if (= i from)
          (cond
           ((not to)
            (reverse (cons `(* ,sre) res)))
           ((= from to)
            (reverse (cons sre (cdr res))))
           (else
            (let lp ((i (+ i 1)) (res res))
              (if (>= i to)
                  (reverse (cons `(? ,sre) res))
                  (lp (+ i 1) (cons `(? ,sre0) res))))))
          (lp (+ i 1) (cons sre0 res))))))

;;> Compile an \var{sre} into a regexp.

;; Here the compiler's state, which chibi's regexp keeps in its own variables, is a record its
;; procedures share, and each compound pattern's rule is a procedure of its own, found in
;; sre-rules by the pattern's head and called by ->rx (chibi's ->rx is one procedure, a case on
;; the head): a procedure the JIT compiles is then one rule, not every rule a program's patterns
;; have used so far, recompiled whole each time one more is first used.
(define-record-type Rx-Builder
  (make-rx-builder index match id names rules non-greedy)
  rx-builder?
  (index rxb-index rxb-index-set!)
  (match rxb-match rxb-match-set!)
  (id rxb-id rxb-id-set!)
  (names rxb-names rxb-names-set!)
  (rules rxb-rules rxb-rules-set!)
  (non-greedy rxb-non-greedy rxb-non-greedy-set!))

(define (next-id b)
  (let ((res (rxb-id b))) (rxb-id-set! b (+ res 1)) res))

(define (make-submatch-state b sre flags next index)
  (let* ((n3 (make-epsilon-state next (next-id b)))
         (n2 (->rx b sre flags n3))
         (n1 (make-epsilon-state n2 (next-id b)))
         (non-greedy? (non-greedy-sre? sre)))
    (state-match-set! n1 index)
    (state-match-rule-set! n1 'left)
    (state-match-set! n3 (+ index 1))
    (state-match-rule-set! n3 (if non-greedy? 'non-greedy-left 'right))
    (if non-greedy?
        (rxb-non-greedy-set! b (cons (+ index 1) (rxb-non-greedy b))))
    n1))

;; One call, of the rule sre-rule picks: ->rx stays small, and its one call site, which calls
;; every rule, is not inlined into the rules that call ->rx.
(define (->rx b sre flags next)
  ((sre-rule sre) b sre flags next))

(define (sre-rule sre)
  (cond
   ((or (char? sre) (char-set? sre)) char->rx)
   ((string? sre) string->rx)
   ((symbol? sre) symbol->rx)
   ((and (pair? sre) (symbol? (car sre)) (assq (car sre) sre-rules)) => cdr)
   ((and (pair? sre) (string? (car sre))) char-set->rx)
   (else unknown->rx)))

;; The base cases chars and strings match literally.
(define (char->rx b sre flags next)
  (make-char-state sre flags next (next-id b)))

(define (string->rx b sre flags next)
  (->rx b (cons 'seq (string->list sre)) flags next))

(define (unknown->rx b sre flags next)
  (error "unknown sre" sre))

(define (symbol->rx b sre flags next)
  (let ((cset (lookup-char-set sre flags)))
    (if cset
        (make-char-state cset ~none next (next-id b))
        (symbol-pattern->rx b sre flags next))))

(define (symbol-pattern->rx b sre flags next)
  (case sre
    ((epsilon) next)
    ((bos) (make-char-state match/bos flags next (next-id b)))
    ((eos) (make-char-state match/eos flags next (next-id b)))
    ((bol) (make-char-state match/bol flags next (next-id b)))
    ((eol) (make-char-state match/eol flags next (next-id b)))
    ((bow) (make-char-state match/bow flags next (next-id b)))
    ((eow) (make-char-state match/eow flags next (next-id b)))
    ((nwb) (make-char-state match/nwb flags next (next-id b)))
    ((bog eog)
     (if (flag-set? flags ~ascii?)
         next
         (make-char-state (if (eq? sre 'bog) match/bog match/eog) flags next (next-id b))))
    ((grapheme)
     (if (flag-set? flags ~ascii?)
         (->rx b 'any flags next)
         (->rx b
               `(or (: (* ,char-set:hangul-l) (+ ,char-set:hangul-v)
                       (* ,char-set:hangul-t))
                    (: (* ,char-set:hangul-l) ,char-set:hangul-lv
                       (* ,char-set:hangul-v) (* ,char-set:hangul-t))
                    (: (* ,char-set:hangul-l) ,char-set:hangul-lvt
                       (* ,char-set:hangul-t))
                    (+ ,char-set:hangul-l)
                    (+ ,char-set:hangul-t)
                    (= 2 ,char-set:regional-indicator)
                    (: "\r\n")
                    (: (~ ,char-set:grapheme-control ("\r\n"))
                       (* ,char-set:extend-or-spacing-mark))
                    (or ,char-set:grapheme-control ("\r\n")))
               flags
               next)))
    ((word) (->rx b '(word+ any) flags next))
    (else (error "unknown sre" sre))))

;; Sequencing.  An empty sequence jumps directly to next,
;; otherwise we join the first element to the sequence formed
;; of the remaining elements followed by next.
(define (seq->rx b sre flags next)
  (if (null? (cdr sre))
      next
      ;; Make a dummy intermediate to join the states so that
      ;; we can generate n1 first, preserving the submatch order.
      (let* ((n2 (make-epsilon-state #f (next-id b)))
             (n1 (->rx b (cadr sre) flags n2))
             (n3 (->rx b (cons 'seq (cddr sre)) flags next)))
        (state-next1-set! n2 n3)
        n1)))

;; Alternation.  An empty alternation always fails.
;; Otherwise we fork between any of the alternations, each
;; continuing to next.
(define (or->rx b sre flags next)
  (cond
   ((null? (cdr sre))
    #f)
   ((char-set-sre? sre)
    (make-char-state (sre->char-set sre) flags next (next-id b)))
   ((null? (cddr sre))
    (->rx b (cadr sre) flags next))
   (else
    (let* ((n1 (->rx b (cadr sre) flags next))
           (n2 (->rx b (cons 'or (cddr sre)) flags next)))
      (make-fork-state n1 n2 (next-id b))))))

;; Optionality.  Either match the body or fork to the next
;; state directly.
(define (optional->rx b sre flags next)
  (make-fork-state (->rx b (cons 'seq (cdr sre)) flags next)
                   next (next-id b)))

;; Repetition.  Introduce two fork states which can jump from
;; the end of the loop to the beginning and from the
;; beginning to the end (to skip the first iteration).
(define (zero-or-more->rx b sre flags next)
  (let* ((n2 (make-fork-state next #f (next-id b)))
         (n1 (make-fork-state (->rx b (cons 'seq (cdr sre)) flags n2)
                              n2 (next-id b))))
    (state-next2-set! n2 n1)
    n1))

;; One-or-more repetition.  Same as above but the first
;; transition is required so the rx is simpler - we only
;; need one fork from the end of the loop to the beginning.
(define (one-or-more->rx b sre flags next)
  (let* ((n2 (make-fork-state next #f (next-id b)))
         (n1 (->rx b (cons 'seq (cdr sre)) flags n2)))
    (state-next2-set! n2 n1)
    n1))

;; Exact repetition.
(define (exactly->rx b sre flags next)
  (->rx b (sre-expand-reps (cadr sre) (cadr sre) (cons 'seq (cddr sre)))
        flags next))

;; n-or-more repetition.
(define (at-least->rx b sre flags next)
  (->rx b (sre-expand-reps (cadr sre) #f (cons 'seq (cddr sre)))
        flags next))

;; n-to-m repetition.
(define (repeated->rx b sre flags next)
  (->rx b (sre-expand-reps (cadr sre) (car (cddr sre))
                           (cons 'seq (cdr (cddr sre))))
        flags next))

;; Named submatches just record the name for the current
;; match and rewrite as a non-named submatch.
(define (submatch-named->rx b sre flags next)
  (cond
   ((flag-set? flags ~nocapture?)
    (->rx b (cons 'seq (cddr sre)) flags next))
   (else
    (rxb-names-set! b (cons (cons (cadr sre) (+ 1 (rxb-match b))) (rxb-names b)))
    (->rx b (cons 'submatch (cddr sre)) flags next))))

(define (submatch-named-list->rx b sre flags next)
  (cond
   ((flag-set? flags ~nocapture?)
    (->rx b (cons 'seq (cddr sre)) flags next))
   (else
    (rxb-names-set! b (cons (cons (cadr sre) (rxb-match b)) (rxb-names b)))
    (->rx b (cons 'submatch-list (cddr sre)) flags next))))

;; A submatch wraps next with an epsilon transition before
;; next, setting the start and end index on the result and
;; wrapped next respectively.
(define (submatch->rx b sre flags next)
  (cond
   ((flag-set? flags ~nocapture?)
    (->rx b (cons 'seq (cdr sre)) flags next))
   (else
    (let ((index (rxb-index b)))
      (rxb-match-set! b (+ (rxb-match b) 1))
      (rxb-index-set! b (+ index 2))
      (rxb-rules-set! b `((,index . ,(+ index 1)) ,@(rxb-rules b)))
      (make-submatch-state b (cons 'seq (cdr sre)) flags next index)))))

;; A submatch-list wraps a range of submatch results into a
;; single match value.
(define (submatch-list->rx b sre flags next)
  (cond
   ((flag-set? flags ~nocapture?)
    (->rx b (cons 'seq (cdr sre)) flags next))
   (else
    (let* ((num (rxb-match b))
           (index (rxb-index b)))
      (rxb-match-set! b (+ num 1))
      (rxb-index-set! b (+ index 1))
      (rxb-rules-set! b `(,index ,@(rxb-rules b)))
      (let* ((n2 (make-epsilon-state next (next-id b)))
             (n1 (->rx b (cons 'submatch (cdr sre)) flags n2)))
        (state-match-set! n2 (list index num (rxb-match b)))
        (state-match-rule-set! n2 'list)
        n1)))))

(define (char-set->rx b sre flags next)
  (make-char-state (sre->char-set sre flags) ~none next (next-id b)))

(define (word->rx b sre flags next)
  (->rx b `(: bow ,@(cdr sre) eow) flags next))

(define (word+->rx b sre flags next)
  (->rx b `(word (+ ,(if (equal? '(any) (cdr sre))
                         'word-constituent
                         (char-set-intersection
                          char-set:word-constituent
                          (sre->char-set `(or ,@(cdr sre)) flags)))))
        flags
        next))

;; TODO: The look-around assertions are O(n^d) where d is the
;; nesting depth of the assertions, i.e. quadratic for one
;; look-ahead, cubic for a look-behind inside a look-ahead,
;; etc.  We could consider instead advancing the look-aheads
;; together from the current position (and advancing the
;; look-behinds from the beginning) and checking if the
;; corresponding state matches.  The trick is the look-aheads
;; don't necessarily have the same length - we have to keep
;; advancing until they resolve and keep or prune the
;; corresponding non-look-ahead states accordingly.
(define (look-around->rx make-matcher)
  (lambda (b sre flags next)
    (make-char-state (make-matcher (cdr sre)) flags next (next-id b))))

(define (with-flags->rx update flag)
  (lambda (b sre flags next)
    (->rx b `(: ,@(cdr sre)) (update flags flag) next)))

;; Each compound pattern's head, and its rule.
(define sre-rules
  (let ((rules
         (list (cons '(seq :) seq->rx)
               (cons (list 'or (string->symbol "|")) or->rx)
               (cons '(? optional ?? non-greedy-optional) optional->rx)
               (cons '(* zero-or-more *? non-greedy-zero-or-more) zero-or-more->rx)
               (cons '(+ one-or-more) one-or-more->rx)
               (cons '(= exactly) exactly->rx)
               (cons '(>= at-least) at-least->rx)
               (cons '(** repeated **? non-greedy-repeated) repeated->rx)
               (cons '(-> => submatch-named) submatch-named->rx)
               (cons '(*-> *=> submatch-named-list) submatch-named-list->rx)
               (cons '($ submatch) submatch->rx)
               (cons '(*$ submatch-list) submatch-list->rx)
               (cons '(~ - & / complement difference and char-range char-set) char-set->rx)
               (cons '(word) word->rx)
               (cons '(word+) word+->rx)
               (cons '(look-ahead) (look-around->rx match/look-ahead))
               (cons '(look-behind) (look-around->rx match/look-behind))
               (cons '(neg-look-ahead) (look-around->rx match/neg-look-ahead))
               (cons '(neg-look-behind) (look-around->rx match/neg-look-behind))
               (cons '(w/case) (with-flags->rx flag-clear ~ci?))
               (cons '(w/nocase) (with-flags->rx flag-join ~ci?))
               (cons '(w/unicode) (with-flags->rx flag-clear ~ascii?))
               (cons '(w/ascii) (with-flags->rx flag-join ~ascii?))
               (cons '(w/nocapture) (with-flags->rx flag-join ~nocapture?)))))
    (let lp ((rules rules) (res '()))
      (if (null? rules)
          (reverse res)
          (lp (cdr rules)
              (let lp2 ((heads (caar rules)) (res res))
                (if (null? heads)
                    res
                    (lp2 (cdr heads) (cons (cons (car heads) (cdar rules)) res)))))))))

(define (regexp sre . o)
  (let ((flags (parse-flags (and (pair? o) (car o)))))
    (if (regexp? sre)
        sre
        (let* ((b (make-rx-builder 2 0 0 '() (list (cons 0 1)) '()))
               (start (make-submatch-state
                       b sre flags (make-accept-state (next-id b)) 0)))
          (make-rx start (rxb-match b) (rxb-index b) (rxb-non-greedy b)
                   (list->vector (reverse (rxb-rules b))) (rxb-names b) sre
                   (rxb-id b))))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Utilities

;;> The fundamental regexp matching iterator.  Repeatedly searches
;;> \var{str} for the regexp \var{re} so long as a match can be found.
;;> On each successful match, applies \scheme{(\var{kons} \var{i}
;;> \var{regexp-match} \var{str} \var{acc})} where \var{i} is the
;;> index since the last match (beginning with
;;> \var{start}),\var{regexp-match} is the resulting match, and
;;> \var{acc} is the result of the previous \var{kons} application,
;;> beginning with \var{knil}.  When no more matches can be found,
;;> calls \var{finish} with the same arguments, except that
;;> \var{regexp-match} is \scheme{#f}.
;;>
;;> By default \var{finish} just returns \var{acc}.

(define (regexp-fold rx kons knil str . o)
  (let* ((rx (regexp rx))
         (finish (if (pair? o) (car o) (lambda (from md str acc) acc)))
         (o (if (pair? o) (cdr o) o))
         (start (string-start-arg str o))
         (end (string-end-arg str (if (pair? o) (cdr o) o))))
    (let lp ((i start)
             (from start)
             (acc knil))
      (cond
       ((and (string-cursor<? i end) (regexp-run-offsets #t rx str i end))
        => (lambda (md)
             (let ((j (regexp-match-ref md 1)))
               (lp (if (and (string-cursor=? i j) (string-cursor<? j end))
                       (string-cursor-next str j)
                       j)
                   j
                   (kons (string-cursor->index str from) md str acc)))))
       (else
        (finish (string-cursor->index str from) #f str acc))))))

;;> Extracts all non-empty substrings of \var{str} which match
;;> \var{re} between \var{start} and \var{end} as a list of strings.

(define (regexp-extract rx str . o)
  (apply regexp-fold
         rx
         (lambda (from md str a)
           (let ((s (regexp-match-submatch md 0)))
             (if (equal? s "") a (cons s a))))
         '()
         str
         (lambda (from md str a) (reverse a))
         o))

;;> Splits \var{str} into a list of strings separated by matches of
;;> \var{re}.

(define (regexp-split rx str . o)
  ;; start and end in indices passed to regexp-fold
  (let ((start (if (pair? o) (car o) 0))
        (end (if (and (pair? o) (pair? (cdr o))) (cadr o) (string-length str))))
    (regexp-fold
     rx
     (lambda (from md str a)
       (let ((i (regexp-match-submatch-start md 0))
             (j (regexp-match-submatch-end md 0)))
         (if (eqv? i j)
             a
             (cons j
                   (cons (substring str (car a) i) (cdr a))))))
     (cons start '())
     str
     (lambda (from md str a)
       (reverse (cons (substring str (car a) end) (cdr a))))
     start
     end)))

;;> Partitions \var{str} into a list of non-empty strings
;;> matching \var{re}, interspersed with the unmatched portions
;;> of the string.  The first and every odd element is an unmatched
;;> substring, which will be the empty string if \var{re} matches
;;> at the beginning of the string or end of the previous match.  The
;;> second and every even element will be a substring matching
;;> \var{re}.  If the final match ends at the end of the string,
;;> no trailing empty string will be included.  Thus, in the
;;> degenerate case where \var{str} is the empty string, the
;;> result is \scheme{("")}.

(define (regexp-partition rx str . o)
  (let ((start (if (pair? o) (car o) 0))
        (end (if (and (pair? o) (pair? (cdr o))) (cadr o) (string-length str))))
    (define (kons from md str a)
      (let ((i (regexp-match-submatch-start md 0))
            (j (regexp-match-submatch-end md 0)))
        (if (eqv? i j)
            a
            (let ((left (substring str (car a) i)))
              (cons j
                    (cons (regexp-match-submatch md 0)
                          (cons left (cdr a))))))))
    (define (final from md str a)
      (if (or (< from end) (null? (cdr a)))
          (cons (substring str (car a) end) (cdr a))
          (cdr a)))
    (reverse (regexp-fold rx kons (cons start '()) str final start end))))

;;> Returns a new string replacing the \var{count}th match of \var{re}
;;> in \var{str} the \var{subst}, where the zero-indexed \var{count}
;;> defaults to zero (i.e. the first match).  If there are not
;;> \var{count} matches, returns the selected substring unmodified.

;;> \var{subst} can be a string, an integer or symbol indicating the
;;> contents of a numbered or named submatch of \var{re},\scheme{'pre}
;;> for the substring to the left of the match, or \scheme{'post} for
;;> the substring to the right of the match.

;;> The optional parameters \var{start} and \var{end} restrict both
;;> the matching and the substitution, to the given indices, such that
;;> the result is equivalent to omitting these parameters and
;;> replacing on \scheme{(substring str start end)}. As a convenience,
;;> a value of \scheme{#f} for \var{end} is equivalent to
;;> \scheme{(string-length str)}.

(define (regexp-replace rx str subst . o)
  (let* ((start (if (and (pair? o) (car o)) (car o) 0))
         (o (if (pair? o) (cdr o) '()))
         (end (if (and (pair? o) (car o)) (car o) (string-length str)))
         (o (if (pair? o) (cdr o) '()))
         (count (if (pair? o) (car o) 0)))
    (let lp ((i start) (count count))
      (let ((m (regexp-search rx str i end)))
        (cond
         ((not m) str)
         ((positive? count)
          (lp (regexp-match-submatch-end m 0) (- count 1)))
         (else
          (string-concatenate
           (cons
            (substring str start (regexp-match-submatch-start m 0))
            (append
             (reverse (regexp-apply-match m str subst start end))
             (list (substring str (regexp-match-submatch-end m 0) end)))))))))))

;;> Equivalent to \var{regexp-replace}, but replaces all occurrences
;;> of \var{re} in \var{str}.

(define (regexp-replace-all rx str subst . o)
  (let* ((start (if (and (pair? o) (car o)) (car o) 0))
         (o (if (pair? o) (cdr o) '()))
         (end (if (and (pair? o) (car o)) (car o) (string-length str))))
    (regexp-fold
     rx
     (lambda (i m str acc)
       (let ((m-start (regexp-match-submatch-start m 0)))
         (append (regexp-apply-match m str subst start end)
                 (if (>= i m-start)
                     acc
                     (cons (substring str i m-start) acc)))))
     '()
     str
     (lambda (i m str acc)
       (let ((end (string-length str)))
         (string-concatenate-reverse
          (if (>= i end)
              acc
              (cons (substring str i end) acc)))))
     start end)))

(define (regexp-apply-match m str ls start end)
  (let lp ((ls ls) (res '()))
    (cond
     ((null? ls)
      res)
     ((not (pair? ls))
      (lp (list ls) res))
     ((integer? (car ls))
      (lp (cdr ls) (cons (or (regexp-match-submatch m (car ls)) "") res)))
     ((procedure? (car ls))
      (lp (cdr ls) (cons ((car ls) m) res)))
     ((symbol? (car ls))
      (case (car ls)
        ((pre)
         (lp (cdr ls)
             (cons (substring str start (regexp-match-submatch-start m 0))
                   res)))
        ((post)
         (lp (cdr ls)
             (cons (substring str (regexp-match-submatch-end m 0) end)
                   res)))
        (else
         (cond
          ((assq (car ls) (regexp-match-names m))
           => (lambda (x) (lp (cons (cdr x) (cdr ls)) res)))
          (else
           (error "unknown match replacement" (car ls)))))))
     (else
      (lp (cdr ls) (cons (car ls) res))))))

