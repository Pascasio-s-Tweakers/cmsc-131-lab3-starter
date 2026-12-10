;
; lines.asm - index_lines, a file buffer to a list of lines. Callable from C.
;
; The contract, from driver.c:
;
;       int max                     [ebp+20]
;       struct line *out            [ebp+16]
;       int len                     [ebp+12]
;       char *buf                   [ebp+8]
;
;       struct line { int offset; int length; };
;
; Fill out with one entry per line and return the number of entries
; written. The capacity is a hard limit: stop when out is full and return
; what you wrote. max == 0 writes nothing and returns 0.
;
; Requirements from the manual:
;
;   * A line's length EXCLUDES its trailing newline.
;   * A file with no trailing newline still indexes its last line.
;   * An empty file (len == 0) has zero lines.
;   * Preserve ebx, esi, edi, and ebp. Return the count in eax.
;   * No calls into the C standard library.
;
; The manual calls this "buffer to line index". The driver reads the file
; into one buffer and uses this index to treat it as a list of lines.
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _index_lines index_lines
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

segment .text
        global  _index_lines

; Locals:
;       [ebp-4]   the line count, read back after popa
;
; Registers in the loop:
;       edi       scan pointer, advanced by repne scasb
;       ecx       bytes left to scan
;       ebx       start of the current line
;       esi       next free entry in out
;       edx       max
;
; Each repne scasb finds the next newline. A hit closes the line from ebx
; up to the newline. A miss means the bytes from ebx to the end of the
; buffer are a final line with no newline. Running out of bytes right
; after a newline adds nothing, so a trailing newline does not make an
; extra empty line.

_index_lines:
        enter   4,0
        pusha
        cld

        mov     edi, [ebp+8]            ; edi = buf
        mov     ecx, [ebp+12]           ; ecx = len
        mov     esi, [ebp+16]           ; esi = out
        mov     edx, [ebp+20]           ; edx = max
        mov     dword [ebp-4], 0        ; count = 0
        mov     ebx, edi                ; the first line starts at buf

        test    ecx, ecx
        jz      .exit                   ; an empty file has no lines
        test    edx, edx
        jz      .exit                   ; no room for any entry

.next_line:
        test    ecx, ecx
        jz      .exit                   ; the buffer ended on a newline
        cmp     [ebp-4], edx
        jae     .exit                   ; out is full

        mov     al, 0x0A
        repne   scasb                   ; edi = one past the newline
        jne     .last_line              ; no newline left

        mov     eax, ebx
        sub     eax, [ebp+8]
        mov     [esi], eax              ; offset = line start - buf
        lea     eax, [edi-1]
        sub     eax, ebx
        mov     [esi+4], eax            ; length = newline - line start
        add     esi, 8
        inc     dword [ebp-4]
        mov     ebx, edi                ; the next line starts after it
        jmp     .next_line

.last_line:
        mov     eax, ebx
        sub     eax, [ebp+8]
        mov     [esi], eax              ; offset = line start - buf
        mov     eax, edi
        sub     eax, ebx
        mov     [esi+4], eax            ; length = buffer end - line start
        inc     dword [ebp-4]

.exit:
        popa
        mov     eax, [ebp-4]            ; return the count
        leave
        ret
