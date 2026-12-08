;; SRFI 4, Homogeneous numeric vector datatypes (design.md D21; docs/srfi.md): superseded by SRFI 160,
;; "based on SRFI 4", whose (srfi 160 base) has its eight procedures for its ten types, re-exported
;; here. Their @vector->list takes SRFI 160's optional start and end as well. SRFI 4's #s8(...)
;; external representation is SRFI 160's, which write prints.
(define-library (srfi 4)
  (import (srfi 160 base))
  (export make-u8vector make-s8vector make-u16vector make-s16vector make-u32vector make-s32vector make-u64vector make-s64vector make-f32vector make-f64vector)
  (export u8vector s8vector u16vector s16vector u32vector s32vector u64vector s64vector f32vector f64vector)
  (export u8vector? s8vector? u16vector? s16vector? u32vector? s32vector? u64vector? s64vector? f32vector? f64vector?)
  (export u8vector-length s8vector-length u16vector-length s16vector-length u32vector-length s32vector-length u64vector-length s64vector-length f32vector-length f64vector-length)
  (export u8vector-ref s8vector-ref u16vector-ref s16vector-ref u32vector-ref s32vector-ref u64vector-ref s64vector-ref f32vector-ref f64vector-ref)
  (export u8vector-set! s8vector-set! u16vector-set! s16vector-set! u32vector-set! s32vector-set! u64vector-set! s64vector-set! f32vector-set! f64vector-set!)
  (export u8vector->list s8vector->list u16vector->list s16vector->list u32vector->list s32vector->list u64vector->list s64vector->list f32vector->list f64vector->list)
  (export list->u8vector list->s8vector list->u16vector list->s16vector list->u32vector list->s32vector list->u64vector list->s64vector list->f32vector list->f64vector))
