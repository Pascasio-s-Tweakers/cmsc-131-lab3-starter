;
; lines.asm - index_lines, a file buffer to a list of lines. Callable from C.
;
; This is your starting point: it assembles and links as-is, so the build
; works before you write any code. Right now it returns 0 lines, which makes
; rengrep print nothing. Your job is to replace that with the index
; described below.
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
; The manual calls this "buffer to line index". Walk the buffer, find the
; newlines yourself, and record where each line starts and how long it
; is. The driver reads the file into one buffer and uses your index to
; treat it as a list of lines.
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

_index_lines:
        enter   4,0
        pusha

        ;
        ; TODO: build the index.
        ;
        ; Walk buf looking for newline bytes (0x0A). Each newline closes
        ; the line that ended before it. The tricky cases:
        ;
        ;   * If the file does not end with a newline, the bytes after the
        ;     last newline still form a line. The last entry has no
        ;     newline and must still be indexed.
        ;   * An empty file produces zero lines, not one empty line.
        ;
        ; Watch the max capacity too. out holds max entries. A file of len
        ; bytes has at most len lines, when every byte is a newline, so the
        ; caller's max is always big enough. The routine must still stop
        ; writing at max.
        ;
        mov edi, [ebp+8]      ; buf
        mov ecx, [ebp+12]     ; len
        mov esi, [ebp+16]     ; out
        mov edx, [ebp+20]     ; max
        mov dword [ebp-4], 0     ; line count
        
        mov ebx, edi          ; start of buffer for offset calculation
        cmp ecx, 0
        je .exit               ; if len == 0, exit with 0 lines
        cmp edx, 0
        je .exit               ; if max == 0, exit with 0 lines
.buffer_loop:
        test ecx, ecx
        jz .exit
        cmp [ebp-4], edx
        jae .exit               ; if line count >= max, exit
        
        cld
        mov al, 0x0A          ; newline character
        repne scasb            ; search for newline in buffer
        jne .last_line          ; if not found, handle last line
        ; found a newline
        mov eax, ebx            ; start address
        sub eax, [ebp+8]            ; subtract buffer start to get offset
        mov [esi], eax          ; store offset
        lea eax, [edi-1]           ; load address of newline
        sub eax, ebx            ; subtract start of line to get length
        mov [esi+4], eax        ; store length
        add esi, 8              ; move to next line entry
        inc dword [ebp-4]       ; increment line count
        mov ebx, edi             ; update start of line to after newline
        jmp .buffer_loop
.last_line:
        mov eax, ebx            ; start address
        sub eax, [ebp+8]            ; subtract buffer start to get offset
        mov [esi], eax          ; store offset
        lea eax, [edi]          ; load address of end of buffer, since no newline was found
        sub eax, ebx            ; subtract start of line to get length
        mov [esi+4], eax        ; store length
        inc dword [ebp-4]       ; increment line count
.exit:
        popa
        mov     eax, [ebp-4]  ; return line count
        leave
        ret
