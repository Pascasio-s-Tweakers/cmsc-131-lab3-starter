;
; match.asm - line_matches, substring search with case folding and word
; boundaries. Callable from C.
;
; This is your starting point: it assembles and links as-is, so the build
; works before you write any code. Right now it always returns 0 (no
; match), which makes rengrep print nothing. Your job is to replace that
; with the search described below.
;
; The contract, from driver.c:
;
;       int line_matches(char *line, int linelen,
;                        char *pat, int patlen,
;                        int fold, int whole)
;
; so on the stack after a cdecl call:
;       [ebp+8]  = line
;       [ebp+12] = linelen
;       [ebp+16] = pat
;       [ebp+20] = patlen
;       [ebp+24] = fold
;       [ebp+28] = whole
;
; Return 1 in eax if pat occurs in line, 0 otherwise.
;
; Requirements from the manual:
;
;   * Use the x86 string instructions for the inner comparison. repe cmpsb
;     at minimum. A mov/cmp loop does not satisfy the activity.
;   * fold: compare case-insensitively WITHOUT modifying the buffer. Fold
;     in a register at comparison time. This path cannot use repe cmpsb
;     (it compares raw bytes), so a folding loop for that path is expected.
;   * whole: a match counts only when the byte before the match and the
;     byte after it are both non-word characters or absent. A failed
;     word-boundary check does NOT end the search. Keep scanning.
;   * The search bound is linelen - patlen, not linelen. Compare it with a
;     signed jump. When patlen is larger than linelen the difference is
;     negative. An unsigned jump reads it as enormous, and the scan runs
;     off the line into memory the process does not own and faults. This
;     is the Block 5 lesson.
;   * An empty pattern matches at every position, as it does in grep. A
;     rep prefix with ecx = 0 executes nothing and leaves the flags as they
;     were, so set ZF yourself before repe cmpsb. A bottom-tested folding
;     loop needs its own guard.
;   * Set cld explicitly. The direction flag persists across calls and
;     assuming it is clear is how a routine that works alone breaks when
;     called after something else.
;   * Preserve ebx, esi, edi, and ebp. Return in eax.
;   * No calls into the C standard library.
;
; Word characters are A-Z, a-z, 0-9, and _.
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _line_matches line_matches
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

segment .text
        global  _line_matches

_line_matches:
        enter   32,0
        pusha
        cld

        ; Locals:
        ;   [ebp-4]   linelen
        ;   [ebp-8]   patlen
        ;   [ebp-12]  pat
        ;   [ebp-16]  search limit (linelen - patlen)
        ;   [ebp-20]  current start offset
        ;   [ebp-24]  whole flag
        ;   [ebp-28]  fold flag

        mov     eax, [ebp+12]           ; linelen
        mov     [ebp-4], eax
        mov     ecx, [ebp+20]           ; patlen
        mov     [ebp-8], ecx
        mov     esi, [ebp+16]           ; pat
        mov     [ebp-12], esi
        mov     ebx, [ebp+8]            ; line base

        mov     edx, [ebp+24]           ; fold
        mov     [ebp-28], edx
        mov     edx, [ebp+28]           ; whole
        mov     [ebp-24], edx

        ; A negative or too-large pattern cannot match. limit is signed:
        ; comparing it with an unsigned jump would turn a negative limit
        ; into an enormous one and walk off the line.
        cmp     dword [ebp-8], 0
        jl      .no_match
        mov     edx, [ebp-4]
        sub     edx, [ebp-8]            ; limit = linelen - patlen
        js      .no_match
        mov     [ebp-16], edx

        mov     dword [ebp-20], 0       ; start = 0

.search_loop:
        mov     eax, [ebp-20]
        cmp     eax, [ebp-16]
        jg      .no_match               ; signed: start > limit

        cmp     dword [ebp-28], 0
        jne     .fold_compare

        ; Fast path: repe cmpsb over patlen raw bytes.
        lea     esi, [ebx+eax]          ; line + start
        mov     edi, [ebp-12]           ; pat
        mov     ecx, [ebp-8]
        test    ecx, ecx
        jz      .candidate              ; empty pattern: ZF set by test
        repe    cmpsb
        jne     .next_start
        jmp     .candidate

        ; Folding path: compare a byte at a time, changing A-Z to a-z on
        ; both sides in registers. The buffers stay untouched.
.fold_compare:
        lea     esi, [ebx+eax]          ; line + start
        mov     edi, [ebp-12]           ; pat
        mov     ecx, [ebp-8]
        test    ecx, ecx
        jz      .candidate
.fold_loop:
        mov     al, [esi]
        mov     dl, [edi]
        cmp     al, 'A'
        jb      .line_folded
        cmp     al, 'Z'
        ja      .line_folded
        add     al, 32
.line_folded:
        cmp     dl, 'A'
        jb      .pat_folded
        cmp     dl, 'Z'
        ja      .pat_folded
        add     dl, 32
.pat_folded:
        cmp     al, dl
        jne     .next_start
        inc     esi
        inc     edi
        dec     ecx
        jnz     .fold_loop

.candidate:
        cmp     dword [ebp-24], 0
        je      .match

        ; Whole word: the byte before the match and the byte after it
        ; must be non-word or absent.
        mov     eax, [ebp-20]
        test    eax, eax
        jz      .before_ok
        mov     dl, [ebx+eax-1]
        mov     al, dl
        or      al, 32                  ; fold for the class test only
        cmp     al, 'a'
        jb      .before_digit
        cmp     al, 'z'
        jbe     .next_start
.before_digit:
        cmp     dl, '0'
        jb      .before_underscore
        cmp     dl, '9'
        jbe     .next_start
.before_underscore:
        cmp     dl, '_'
        je      .next_start
.before_ok:
        mov     eax, [ebp-20]
        add     eax, [ebp-8]            ; first byte after the match
        cmp     eax, [ebp-4]
        jge     .match                  ; at or past linelen: absent
        mov     dl, [ebx+eax]
        mov     al, dl
        or      al, 32
        cmp     al, 'a'
        jb      .after_digit
        cmp     al, 'z'
        jbe     .next_start
.after_digit:
        cmp     dl, '0'
        jb      .after_underscore
        cmp     dl, '9'
        jbe     .next_start
.after_underscore:
        cmp     dl, '_'
        je      .next_start

.match:
        popa
        mov     eax, 1
        leave
        ret

.next_start:
        inc     dword [ebp-20]
        jmp     .search_loop

.no_match:
        popa
        xor     eax, eax
        leave
        ret
