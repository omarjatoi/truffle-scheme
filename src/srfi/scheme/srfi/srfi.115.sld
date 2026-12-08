;; SRFI 115, Scheme Regular Expressions (design.md D21; docs/srfi.md): the SRFI's sample
;; implementation, chibi-scheme 0.12's (chibi regexp) (lib/chibi/regexp.sld and regexp.scm, Alex
;; Shinn, BSD-3-Clause) with the char-sets of (chibi char-set boundary) (boundary.scm, placed in
;; the public domain), ported to portable R7RS over SRFI 14's char-sets: 115/regexp.scm and
;; 115/boundary.scm keep their notices, and say what changed.
;;
;; A Thompson NFA that advances every state it is in together, one character at a time, and never
;; backtracks: matching takes time linear in the string (for a pattern without look-around) and
;; space in proportion to the pattern alone, and nothing recurses on the string (AGENTS.md rule 4).
;; The char-sets of a Unicode context (the default) are SRFI 14's full Unicode sets, so alpha,
;; lower, upper, numeric and space are what char-alphabetic?, char-lower-case?,
;; char-upper-case?, char-numeric? and char-whitespace? accept; those of an ASCII context (w/ascii)
;; are their ASCII characters, as the SRFI defines them. Like chibi's, it has non-greedy patterns
;; and look-around, not backreferences ("Optional").
;;
;; Exports what SRFI 115 names; chibi's regexp-match->sexp, regexp-match-submatch/list and its
;; low-level procedures are not.
;;
;; Copyright (c) 2009-2021 Alex Shinn. All rights reserved.
;;
;; Redistribution and use in source and binary forms, with or without modification, are permitted
;; provided that the following conditions are met: 1. Redistributions of source code must retain
;; the above copyright notice, this list of conditions and the following disclaimer. 2.
;; Redistributions in binary form must reproduce the above copyright notice, this list of
;; conditions and the following disclaimer in the documentation and/or other materials provided
;; with the distribution. 3. The name of the author may not be used to endorse or promote products
;; derived from this software without specific prior written permission.
;;
;; THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES,
;; INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A
;; PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT,
;; INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED
;; TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
;; INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
;; LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
;; SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
(define-library (srfi 115)
  (import (scheme base) (scheme char) (srfi 14))
  (export regexp regexp? valid-sre? rx regexp->sre char-set->sre
          regexp-matches regexp-matches? regexp-search
          regexp-replace regexp-replace-all regexp-match->list
          regexp-fold regexp-extract regexp-split regexp-partition
          regexp-match? regexp-match-count
          regexp-match-submatch
          regexp-match-submatch-start regexp-match-submatch-end)
  ;; The char-sets of an ASCII context (chibi's regexp.sld, for implementations without chibi's
  ;; (chibi char-set ascii)).
  (begin
    (define %char-set:letter
      (char-set-intersection char-set:ascii char-set:letter))
    (define %char-set:lower-case
      (char-set-intersection char-set:ascii char-set:lower-case))
    (define %char-set:upper-case
      (char-set-intersection char-set:ascii char-set:upper-case))
    (define %char-set:digit
      (char-set-intersection char-set:ascii char-set:digit))
    (define %char-set:letter+digit
      (char-set-intersection char-set:ascii char-set:letter+digit))
    (define %char-set:punctuation
      (char-set-intersection char-set:ascii char-set:punctuation))
    (define %char-set:symbol
      (char-set-intersection char-set:ascii char-set:symbol)))
  (include "115/boundary.scm")
  (include "115/regexp.scm"))
