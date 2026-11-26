;
; args.asm - parse_args, the command line to a flag set, a pattern, and a
; file name. Callable from C.
;
; This is your starting point: it assembles and links as-is, so the build
; works before you write any code. Right now it returns -1, which makes
; rengrep print its usage line for every command. Nothing else runs until
; this routine works, so write it first. It is the shortest of the four.
;
; The contract, from driver.c:
;
;       struct args *out            [ebp+16]
;       char **argv                 [ebp+12]
;       int argc                    [ebp+8]
;
;       int parse_args(int argc, char **argv, struct args *out)
;
;       struct args { int flags; char *pattern; char *path; };
;                     +0         +4             +8
;
;       FLAG_N = 1, FLAG_C = 2, FLAG_V = 4, FLAG_I = 8, FLAG_W = 16
;
; Fill out and return 0. Return -1 when the pattern or the file is missing,
; or when a third positional token appears. Return the offending character,
; as a positive number, on an unknown flag. The driver prints it.
;
; Requirements from the manual:
;
;   * A token whose first byte is '-' and whose second byte is not NUL is a
;     flag group, wherever it appears. -nvi is -n -v -i. "-" alone is not a
;     flag group.
;   * Every other token is positional. The first is the pattern, the second
;     is the file.
;   * Keep the flag characters in a table, in bit order, and find each one
;     with scasb. The bit is 1 shifted left by the table index. A chain of
;     cmp/je is the structure the rubric marks down.
;   * Set cld explicitly. scasb honours the direction flag.
;   * Preserve ebx, esi, edi, and ebp. Return in eax.
;   * No calls into the C standard library.
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _parse_args parse_args
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

segment .data

; The flag characters in bit order. A character's bit is 1 shifted left by
; its index here: n=1, c=2, v=4, i=8, w=16.
flag_table      db      "ncviw"
FLAG_COUNT      equ     $ - flag_table

segment .text
        global  _parse_args

; Locals:
;       [ebp-4]   the return value, read back after popa
;       [ebp-8]   argv + argc, one past the last token

_parse_args:
        enter   8,0
        pusha
        cld

        mov     edx, [ebp+16]           ; edx = out
        mov     dword [edx], 0          ; out->flags
        mov     dword [edx+4], 0        ; out->pattern
        mov     dword [edx+8], 0        ; out->path

        mov     ebx, [ebp+12]           ; ebx = argv
        mov     eax, [ebp+8]
        lea     eax, [ebx+eax*4]
        mov     [ebp-8], eax            ; end of argv
        add     ebx, 4                  ; skip argv[0]

.next_token:
        cmp     ebx, [ebp-8]
        jae     .tokens_done
        mov     esi, [ebx]              ; esi = this token

        ; A flag group starts with '-' and has at least one more byte.
        cmp     byte [esi], '-'
        jne     .positional
        cmp     byte [esi+1], 0
        je      .positional
        inc     esi                     ; esi = first flag byte

.next_flag:
        xor     eax, eax                ; zero-extend the byte for the return
        lodsb
        test    al, al
        jz      .token_done
        mov     edi, flag_table
        mov     ecx, FLAG_COUNT
        repne   scasb
        jne     .unknown_flag
        ; A hit at index k leaves ecx = FLAG_COUNT - 1 - k.
        neg     ecx
        add     ecx, FLAG_COUNT - 1     ; ecx = k
        mov     eax, 1
        shl     eax, cl
        or      [edx], eax
        jmp     .next_flag

.positional:
        cmp     dword [edx+4], 0
        jne     .try_path
        mov     [edx+4], esi            ; first positional: the pattern
        jmp     .token_done
.try_path:
        cmp     dword [edx+8], 0
        jne     .fail                   ; a third positional
        mov     [edx+8], esi            ; second positional: the file

.token_done:
        add     ebx, 4
        jmp     .next_token

.tokens_done:
        cmp     dword [edx+4], 0
        je      .fail
        cmp     dword [edx+8], 0
        je      .fail
        mov     dword [ebp-4], 0
        jmp     .return

.unknown_flag:
        mov     [ebp-4], eax            ; the offending byte, as a positive int
        jmp     .return

.fail:
        mov     dword [ebp-4], -1

.return:
        popa
        mov     eax, [ebp-4]
        leave
        ret
