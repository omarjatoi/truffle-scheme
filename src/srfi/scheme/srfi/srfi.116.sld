;; SRFI 116, Immutable List Library (design.md D21; docs/srfi.md): the sample implementation, from
;; the SRFI 116 repository's ilists/ (commit 3a69295a7131), John Cowan's port of Olin Shivers's
;; SRFI 1 reference to immutable pairs, under its MIT licence and Olin's notice, which
;; 116/ilists-base.scm and 116/ilists-impl.scm keep with what changed. Its exports are the
;; repository's ilists/ilists.sld's.
;;
;; An ipair is a record of its own type (<ilist>): ipair? is false of R7RS's pairs, and car and
;; the rest don't take ipairs, which the SRFI allows ("These procedures are not generic as between
;; ordinary pairs/lists and immutable pairs/lists"). eqv? and eq? treat ipairs as any record.
;; The SRFI asks after finalization that equal? descend into ipairs: R7RS's equal? doesn't (PR
;; M15-10, "Follow-ups"), but the library's procedures that default to equal? (imember, iassoc,
;; idelete, ...) do (116/ilists-base.scm, %ilist-equal?). write shows the record, where the SRFI
;; makes no recommendation.
(define-library (srfi 116)
  (import (scheme base)
          (srfi 128))
  (export iq)
  (export ipair ilist xipair ipair* make-ilist ilist-copy ilist-tabulate iiota)
  (export ipair?)
  (export proper-ilist? ilist? dotted-ilist? not-ipair? null-ilist? ilist=)
  (export icar icdr ilist-ref)
  (export ifirst isecond ithird ifourth ififth isixth iseventh ieighth ininth itenth)
  (export icaar icadr icdar icddr)
  (export icaaar icaadr icadar icaddr icdaar icdadr icddar icdddr)
  (export icaaaar icaaadr icaadar icaaddr icadaar icadadr icaddar icadddr)
  (export icdaaar icdaadr icdadar icdaddr icddaar icddadr icdddar icddddr)
  (export icar+icdr itake idrop ilist-tail)
  (export itake-right idrop-right isplit-at ilast last-ipair)
  (export ilength iappend iconcatenate ireverse iappend-reverse)
  (export izip iunzip1 iunzip2 iunzip3 iunzip4 iunzip5)
  (export icount imap ifor-each ifold iunfold ipair-fold ireduce)
  (export ifold-right iunfold-right ipair-fold-right ireduce-right)
  (export iappend-map ipair-for-each ifilter-map imap-in-order)
  (export ifilter ipartition iremove imember imemq imemv)
  (export ifind ifind-tail iany ievery)
  (export ilist-index itake-while idrop-while ispan ibreak)
  (export idelete idelete-duplicates)
  (export iassoc iassq iassv ialist-cons ialist-delete)
  (export replace-icar replace-icdr)
  (export pair->ipair ipair->pair list->ilist ilist->list)
  (export tree->itree itree->tree gtree->itree gtree->tree)
  (export iapply)
  (export ipair-comparator ilist-comparator)
  (export make-ilist-comparator make-improper-ilist-comparator)
  (export make-ipair-comparator make-icar-comparator make-icdr-comparator)
  (include "116/ilists-base.scm")
  (include "116/ilists-impl.scm"))
