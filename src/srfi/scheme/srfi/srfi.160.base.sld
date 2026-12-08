;; SRFI 160, Homogeneous numeric vector libraries: (srfi 160 base), SRFI 4's eight procedures and
;; the element predicates, for every type (design.md D21, "Homogeneous numeric vectors"; docs/srfi.md).
;; Each is its type's Java primitive (SrfiVecPrimitives), renamed, or for u8vectors, which are
;; bytevectors, R7RS's procedure where it means the same, re-exported. The sample's srfi/160/base.sld
;; builds them on SRFI 4, and complex vectors on records over f32 and f64 vectors; these are the
;; procedures (srfi 160 <type>) exports, so importing both is one binding of each.
(define-library (srfi 160 base)
  (import (rename (only (scheme base)
                        make-bytevector bytevector bytevector?
                        bytevector-length bytevector-u8-ref bytevector-u8-set!)
                  (make-bytevector make-u8vector)
                  (bytevector u8vector)
                  (bytevector? u8vector?)
                  (bytevector-length u8vector-length)
                  (bytevector-u8-ref u8vector-ref)
                  (bytevector-u8-set! u8vector-set!))
          (rename (only (r7rs %primitives)
                        %srfi-160-u8vector->list %srfi-160-list->u8vector %srfi-160-u8?
                        %srfi-160-make-s8vector %srfi-160-s8vector %srfi-160-s8vector?
                        %srfi-160-s8vector-length %srfi-160-s8vector-ref %srfi-160-s8vector-set!
                        %srfi-160-s8vector->list %srfi-160-list->s8vector %srfi-160-s8?
                        %srfi-160-make-u16vector %srfi-160-u16vector %srfi-160-u16vector?
                        %srfi-160-u16vector-length %srfi-160-u16vector-ref %srfi-160-u16vector-set!
                        %srfi-160-u16vector->list %srfi-160-list->u16vector %srfi-160-u16?
                        %srfi-160-make-s16vector %srfi-160-s16vector %srfi-160-s16vector?
                        %srfi-160-s16vector-length %srfi-160-s16vector-ref %srfi-160-s16vector-set!
                        %srfi-160-s16vector->list %srfi-160-list->s16vector %srfi-160-s16?
                        %srfi-160-make-u32vector %srfi-160-u32vector %srfi-160-u32vector?
                        %srfi-160-u32vector-length %srfi-160-u32vector-ref %srfi-160-u32vector-set!
                        %srfi-160-u32vector->list %srfi-160-list->u32vector %srfi-160-u32?
                        %srfi-160-make-s32vector %srfi-160-s32vector %srfi-160-s32vector?
                        %srfi-160-s32vector-length %srfi-160-s32vector-ref %srfi-160-s32vector-set!
                        %srfi-160-s32vector->list %srfi-160-list->s32vector %srfi-160-s32?
                        %srfi-160-make-u64vector %srfi-160-u64vector %srfi-160-u64vector?
                        %srfi-160-u64vector-length %srfi-160-u64vector-ref %srfi-160-u64vector-set!
                        %srfi-160-u64vector->list %srfi-160-list->u64vector %srfi-160-u64?
                        %srfi-160-make-s64vector %srfi-160-s64vector %srfi-160-s64vector?
                        %srfi-160-s64vector-length %srfi-160-s64vector-ref %srfi-160-s64vector-set!
                        %srfi-160-s64vector->list %srfi-160-list->s64vector %srfi-160-s64?
                        %srfi-160-make-f32vector %srfi-160-f32vector %srfi-160-f32vector?
                        %srfi-160-f32vector-length %srfi-160-f32vector-ref %srfi-160-f32vector-set!
                        %srfi-160-f32vector->list %srfi-160-list->f32vector %srfi-160-f32?
                        %srfi-160-make-f64vector %srfi-160-f64vector %srfi-160-f64vector?
                        %srfi-160-f64vector-length %srfi-160-f64vector-ref %srfi-160-f64vector-set!
                        %srfi-160-f64vector->list %srfi-160-list->f64vector %srfi-160-f64?
                        %srfi-160-make-c64vector %srfi-160-c64vector %srfi-160-c64vector?
                        %srfi-160-c64vector-length %srfi-160-c64vector-ref %srfi-160-c64vector-set!
                        %srfi-160-c64vector->list %srfi-160-list->c64vector %srfi-160-c64?
                        %srfi-160-make-c128vector %srfi-160-c128vector %srfi-160-c128vector?
                        %srfi-160-c128vector-length %srfi-160-c128vector-ref %srfi-160-c128vector-set!
                        %srfi-160-c128vector->list %srfi-160-list->c128vector %srfi-160-c128?)
                  (%srfi-160-u8vector->list u8vector->list)
                  (%srfi-160-list->u8vector list->u8vector)
                  (%srfi-160-u8? u8?)
                  (%srfi-160-make-s8vector make-s8vector)
                  (%srfi-160-s8vector s8vector)
                  (%srfi-160-s8vector? s8vector?)
                  (%srfi-160-s8vector-length s8vector-length)
                  (%srfi-160-s8vector-ref s8vector-ref)
                  (%srfi-160-s8vector-set! s8vector-set!)
                  (%srfi-160-s8vector->list s8vector->list)
                  (%srfi-160-list->s8vector list->s8vector)
                  (%srfi-160-s8? s8?)
                  (%srfi-160-make-u16vector make-u16vector)
                  (%srfi-160-u16vector u16vector)
                  (%srfi-160-u16vector? u16vector?)
                  (%srfi-160-u16vector-length u16vector-length)
                  (%srfi-160-u16vector-ref u16vector-ref)
                  (%srfi-160-u16vector-set! u16vector-set!)
                  (%srfi-160-u16vector->list u16vector->list)
                  (%srfi-160-list->u16vector list->u16vector)
                  (%srfi-160-u16? u16?)
                  (%srfi-160-make-s16vector make-s16vector)
                  (%srfi-160-s16vector s16vector)
                  (%srfi-160-s16vector? s16vector?)
                  (%srfi-160-s16vector-length s16vector-length)
                  (%srfi-160-s16vector-ref s16vector-ref)
                  (%srfi-160-s16vector-set! s16vector-set!)
                  (%srfi-160-s16vector->list s16vector->list)
                  (%srfi-160-list->s16vector list->s16vector)
                  (%srfi-160-s16? s16?)
                  (%srfi-160-make-u32vector make-u32vector)
                  (%srfi-160-u32vector u32vector)
                  (%srfi-160-u32vector? u32vector?)
                  (%srfi-160-u32vector-length u32vector-length)
                  (%srfi-160-u32vector-ref u32vector-ref)
                  (%srfi-160-u32vector-set! u32vector-set!)
                  (%srfi-160-u32vector->list u32vector->list)
                  (%srfi-160-list->u32vector list->u32vector)
                  (%srfi-160-u32? u32?)
                  (%srfi-160-make-s32vector make-s32vector)
                  (%srfi-160-s32vector s32vector)
                  (%srfi-160-s32vector? s32vector?)
                  (%srfi-160-s32vector-length s32vector-length)
                  (%srfi-160-s32vector-ref s32vector-ref)
                  (%srfi-160-s32vector-set! s32vector-set!)
                  (%srfi-160-s32vector->list s32vector->list)
                  (%srfi-160-list->s32vector list->s32vector)
                  (%srfi-160-s32? s32?)
                  (%srfi-160-make-u64vector make-u64vector)
                  (%srfi-160-u64vector u64vector)
                  (%srfi-160-u64vector? u64vector?)
                  (%srfi-160-u64vector-length u64vector-length)
                  (%srfi-160-u64vector-ref u64vector-ref)
                  (%srfi-160-u64vector-set! u64vector-set!)
                  (%srfi-160-u64vector->list u64vector->list)
                  (%srfi-160-list->u64vector list->u64vector)
                  (%srfi-160-u64? u64?)
                  (%srfi-160-make-s64vector make-s64vector)
                  (%srfi-160-s64vector s64vector)
                  (%srfi-160-s64vector? s64vector?)
                  (%srfi-160-s64vector-length s64vector-length)
                  (%srfi-160-s64vector-ref s64vector-ref)
                  (%srfi-160-s64vector-set! s64vector-set!)
                  (%srfi-160-s64vector->list s64vector->list)
                  (%srfi-160-list->s64vector list->s64vector)
                  (%srfi-160-s64? s64?)
                  (%srfi-160-make-f32vector make-f32vector)
                  (%srfi-160-f32vector f32vector)
                  (%srfi-160-f32vector? f32vector?)
                  (%srfi-160-f32vector-length f32vector-length)
                  (%srfi-160-f32vector-ref f32vector-ref)
                  (%srfi-160-f32vector-set! f32vector-set!)
                  (%srfi-160-f32vector->list f32vector->list)
                  (%srfi-160-list->f32vector list->f32vector)
                  (%srfi-160-f32? f32?)
                  (%srfi-160-make-f64vector make-f64vector)
                  (%srfi-160-f64vector f64vector)
                  (%srfi-160-f64vector? f64vector?)
                  (%srfi-160-f64vector-length f64vector-length)
                  (%srfi-160-f64vector-ref f64vector-ref)
                  (%srfi-160-f64vector-set! f64vector-set!)
                  (%srfi-160-f64vector->list f64vector->list)
                  (%srfi-160-list->f64vector list->f64vector)
                  (%srfi-160-f64? f64?)
                  (%srfi-160-make-c64vector make-c64vector)
                  (%srfi-160-c64vector c64vector)
                  (%srfi-160-c64vector? c64vector?)
                  (%srfi-160-c64vector-length c64vector-length)
                  (%srfi-160-c64vector-ref c64vector-ref)
                  (%srfi-160-c64vector-set! c64vector-set!)
                  (%srfi-160-c64vector->list c64vector->list)
                  (%srfi-160-list->c64vector list->c64vector)
                  (%srfi-160-c64? c64?)
                  (%srfi-160-make-c128vector make-c128vector)
                  (%srfi-160-c128vector c128vector)
                  (%srfi-160-c128vector? c128vector?)
                  (%srfi-160-c128vector-length c128vector-length)
                  (%srfi-160-c128vector-ref c128vector-ref)
                  (%srfi-160-c128vector-set! c128vector-set!)
                  (%srfi-160-c128vector->list c128vector->list)
                  (%srfi-160-list->c128vector list->c128vector)
                  (%srfi-160-c128? c128?)))
  (export make-u8vector make-s8vector make-u16vector make-s16vector make-u32vector make-s32vector make-u64vector make-s64vector make-f32vector make-f64vector make-c64vector make-c128vector)
  (export u8vector s8vector u16vector s16vector u32vector s32vector u64vector s64vector f32vector f64vector c64vector c128vector)
  (export u8vector? s8vector? u16vector? s16vector? u32vector? s32vector? u64vector? s64vector? f32vector? f64vector? c64vector? c128vector?)
  (export u8vector-length s8vector-length u16vector-length s16vector-length u32vector-length s32vector-length u64vector-length s64vector-length f32vector-length f64vector-length c64vector-length c128vector-length)
  (export u8vector-ref s8vector-ref u16vector-ref s16vector-ref u32vector-ref s32vector-ref u64vector-ref s64vector-ref f32vector-ref f64vector-ref c64vector-ref c128vector-ref)
  (export u8vector-set! s8vector-set! u16vector-set! s16vector-set! u32vector-set! s32vector-set! u64vector-set! s64vector-set! f32vector-set! f64vector-set! c64vector-set! c128vector-set!)
  (export u8vector->list s8vector->list u16vector->list s16vector->list u32vector->list s32vector->list u64vector->list s64vector->list f32vector->list f64vector->list c64vector->list c128vector->list)
  (export list->u8vector list->s8vector list->u16vector list->s16vector list->u32vector list->s32vector list->u64vector list->s64vector list->f32vector list->f64vector list->c64vector list->c128vector)
  (export u8? s8? u16? s16? u32? s32? u64? s64? f32? f64? c64? c128?))
