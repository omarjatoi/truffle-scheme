;;; SPDX-FileCopyrightText: 2016 Marc Nieper-Wißkirchen
;;; SPDX-License-Identifier: MIT

;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation
;; files (the "Software"), to deal in the Software without
;; restriction, including without limitation the rights to use, copy,
;; modify, merge, publish, distribute, sublicense, and/or sell copies
;; of the Software, and to permit persons to whom the Software is
;; furnished to do so, subject to the following conditions:

;; The above copyright notice and this permission notice shall be
;; included in all copies or substantial portions of the Software.

;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS
;; BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
;; ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
;; CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
;; SOFTWARE.

;; SRFI 146's (srfi 146 hash), hashmaps (design.md D21; docs/srfi.md; plan.md M15-25): the sample
;; implementation, from the SRFI 146 repository (commit 28bd72ed4d84), srfi/146/hash.sld, under
;; its notice above (the SRFI's MIT licence). Hashmaps are Gleckler's persistent hash array mapped
;; tries: the bodies of the repository's libraries (gleckler hamt-misc), (gleckler vector-edit),
;; (gleckler hamt) and (gleckler hamt-map) are included here (146/), so none is a library of its
;; own, and their imports are this library's (not the sample's (srfi 158), whose generators
;; 146/hash.scm no longer makes). The SRFI 151 and 143 procedures the HAMT uses are
;; 146/bits.scm's until those SRFIs are libraries (plan.md M15-31, M15-32). Every hash and
;; equality is the key comparator's, called from Scheme (AGENTS.md rule 1). Each file keeps its
;; notice and says what changed.

(define-library (srfi 146 hash)
  (export hashmap hashmap-unfold
	  hashmap? hashmap-contains? hashmap-empty? hashmap-disjoint?
	  hashmap-ref hashmap-ref/default hashmap-key-comparator
	  hashmap-adjoin hashmap-adjoin!
	  hashmap-set hashmap-set!
	  hashmap-replace hashmap-replace!
	  hashmap-delete hashmap-delete! hashmap-delete-all hashmap-delete-all!
	  hashmap-intern hashmap-intern!
	  hashmap-update hashmap-update! hashmap-update/default hashmap-update!/default
	  hashmap-pop hashmap-pop!
	  hashmap-search hashmap-search!
	  hashmap-size hashmap-find hashmap-count hashmap-any? hashmap-every?
	  hashmap-keys hashmap-values hashmap-entries
	  hashmap-map hashmap-map->list hashmap-for-each hashmap-fold
	  hashmap-filter hashmap-filter!
	  hashmap-remove hashmap-remove!
	  hashmap-partition hashmap-partition!
	  hashmap-copy hashmap->alist alist->hashmap alist->hashmap!
	  hashmap=? hashmap<? hashmap>? hashmap<=? hashmap>=?
	  hashmap-union hashmap-intersection hashmap-difference hashmap-xor
	  hashmap-union! hashmap-intersection! hashmap-difference! hashmap-xor!
	  make-hashmap-comparator
	  hashmap-comparator
	  comparator?)
  (import (scheme base)
	  (scheme case-lambda)
	  (srfi 1)
	  (srfi 8)
	  (srfi 128)
	  (srfi 145))
  (include "146/bits.scm")
  (include "146/hamt-misc.scm")
  (include "146/vector-edit.scm")
  (include "146/hamt.scm")
  (include "146/hamt-map.scm")
  (include "146/hash.scm"))
