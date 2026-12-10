<!--no-pdf-->
# CMSC 131 Lab 3 Starter

[![lab3-checks](https://github.com/WhiteLicorice/cmsc-131-lab3-starter/actions/workflows/test.yml/badge.svg)](https://github.com/WhiteLicorice/cmsc-131-lab3-starter/actions/workflows/test.yml)

A grep clone whose correctness is agreement with `grep` itself, byte for byte. The manual is the assignment. This file is the repository's own notes.

## Layout

```text
Makefile            platform preamble and build rules
driver.c            provided: file reading, the line loop, and output
cdecl.h             provided: the cdecl macros for the C boundary
args.asm            yours
match.asm           yours
lines.asm           yours
fmt.asm             yours
run_tests.sh        provided: the correctness gate
contract_test.c     provided: the second pass, in C
contract_regs.asm   provided: register checks for contract_test
LICENSE             provided: the repository licence
tests/              provided: the test corpus
```

## What to Run

On Windows, run these commands in Git Bash, the shell from Block 1. In that
shell, `make` is your alias for `mingw32-make`. On Linux, use
your terminal.

```bash
make
make check
```

`make` builds `rengrep` and `contract_test`. `make check` builds both, then
runs `./run_tests.sh`, which reports each test and exits nonzero when any
of them differ.

The first `make check` takes the longest, often more than a minute on
Windows. It saves the output of your installed `grep` in `.grep-cache`, and
later runs read that saved output. A change to your `grep`, `run_tests.sh`,
or a test file makes the next run save the output again.

The gate has two passes. The first runs your tool and `grep` with the same
arguments and compares the two outputs byte for byte. It does that across
all 32 flag subsets, 7 patterns, and 6 files: 1344 comparisons. The second
is `contract_test`. It calls the four routines directly. It checks the
capacity argument, the boundary rules, the formatter, the parser, and the
register discipline. Both passes run every time, because each one catches
what the other cannot.

## Reading a First Run

The assembly files ship as stubs that assemble and link as-is, so the build
works before you write any code. Right now the parser stub exits 2 for
every command. The gate requires exit 0 for a valid invocation, so all
1345 checks fail. That red run is the correct starting state for a starter.
Expect the first passing cells once `args.asm` and `lines.asm` are in
place, and the badge turns green when the matching and formatting routines
are done.

The provided files are fixtures. The grader compares your fork against the
starter. An edit to `driver.c`, `Makefile`, `run_tests.sh`, or a `tests/`
file appears as a diff in the open.

## Documentation

The three sections at the end of this file are yours. Complete Design Notes
and Subsystem Ownership before the Week 1 progress report. Complete Quirks
and Issues before the Week 3 progress report. Each section says what it
needs. Leave the rest of this file as it is.

---

## Design Notes

Complete this section before the Week 1 progress report. The syllabus asks
for problem analysis, a solution architecture, and an estimated timeline.
Keep each part short. Update it when the plan changes.

### Problem analysis

`rengrep [flags] PATTERN FILE` prints the lines of FILE that contain
PATTERN as a fixed string. A `.` in the pattern matches only a literal dot.
The five flags can be given separately or grouped (`-nvi`), and they can
appear anywhere on the command line:

| Flag | Bit | Effect |
|---|---|---|
| `-n` | 1 | Print each selected line after its 1-based line number and a `:` |
| `-c` | 2 | Print only the number of selected lines. This replaces the line output, so `-n` has no effect |
| `-v` | 4 | Select the lines that do not match |
| `-i` | 8 | Ignore case. `A`-`Z` and `a`-`z` compare equal |
| `-w` | 16 | Match only whole words. The bytes on both sides of the match must be non-word bytes or the edge of the line |

The oracle is the installed GNU grep, run as `LC_ALL=C grep -F`.
rengrep is correct exactly when its output matches grep's byte for byte,
for every flag subset. So grep's behaviour is the specification, including
its edge cases:

- Without `-w`, a pattern found inside a longer word still matches. `cat`
  matches the line `concatenate`.
- With `-w`, an occurrence that fails the boundary test does not reject the
  line. The search goes on to the next occurrence. `cat` matches
  `1cat cat9 cat` at its third occurrence, but it does not match
  `1cat cat9`. Word bytes are `A-Z`, `a-z`, `0-9`, and `_`.
- An empty pattern matches every line.
- A file that does not end in a newline still has a last line. An empty
  file has no lines.

### Solution architecture

`driver.c` does the I/O. It reads the whole file into one buffer, calls the
four assembly routines through cdecl, and writes the output. Each routine is
assembled as its own module:

| Module | Routine | Job |
|---|---|---|
| `args.asm` | `parse_args` | Turns `argv` into a flag mask, the pattern, and the file name |
| `lines.asm` | `index_lines` | Turns the buffer into an array of `{offset, length}` entries, one per line |
| `match.asm` | `line_matches` | Decides whether one line contains the pattern, applying `-i` and `-w` |
| `fmt.asm` | `int_to_dec` | Writes a line number or count as decimal text, for `-n` and `-c` |

**Flag dispatch.** `parse_args` keeps the flag letters in one table,
`"ncviw"`, which is in bit order. For each flag byte, `repne scasb` searches
the table. The index of the hit k is recovered from what is left in `ecx`,
and the flag bit is `1 << k`. A byte that is not in the table is returned as
the error code. The first token that is not a flag group becomes the
pattern, and the second becomes the file.

**Line index.** `index_lines` never copies the buffer. It runs `repne scasb`
for `0x0A` from the start of the current line. A hit records
`offset = start - buf` and `length = newline - start`. A miss with bytes
left records the last line, which has no newline. It stops when it reaches
`max` entries.

**Matching.** `line_matches` tries each start position from 0 to
`linelen - patlen`. Those bounds are compared with signed jumps, so a
pattern longer than the line exits immediately instead of producing a
negative bound. The plain path compares with `repe cmpsb`. The `-i` path
compares byte by byte and folds both bytes in registers, so the buffer is
never written. When `-w` is set, a candidate whose neighbours are word bytes
is skipped and the scan continues.

**Number output.** `int_to_dec` divides by 10, pushing each remainder as an
ASCII digit. Then it pops the digits into the output, which reverses them.
The loop tests at the bottom, so 0 prints as `0`.

**Registers.** Every routine preserves `ebx`, `esi`, `edi`, and `ebp`, and
returns its result in `eax`.

| Routine | Saved with | Locals | Main registers |
|---|---|---|---|
| `parse_args` | `pusha` | result, end of `argv` | `ebx` argv cursor, `esi` token byte, `edi`/`ecx` table scan, `edx` out |
| `index_lines` | `pusha` | count | `edi`/`ecx` scan, `ebx` line start, `esi` out cursor, `edx` max |
| `line_matches` | `pusha` | lengths, bound, start, flags | `ebx` line, `esi`/`edi`/`ecx` compare, `al`/`dl` folded bytes |
| `int_to_dec` | `push ebx`, `push edi` | none | `eax` quotient, `ebx` 10, `edx` remainder, `ecx` digit count, `edi` out |

Every routine that uses a string instruction sets `cld` first.

### Timeline

One line per week. Name the subsystem each week finishes and the member
who owns it.

| Week | Goal | Owner |
|---|---|---|
| 1 | Buffering and lines (`lines.asm`) | Yuan |
| 2 | Matching (`match.asm`) | Renz |
| 3 | Formatting and flags (`fmt.asm`, `args.asm`, added tests) | Eusef, JP |
| 4 | Defense | Eusef, Yuan, Renz, JP |

## Subsystem Ownership

Complete this section before the Week 1 progress report. The manual lists
the three subsystems. Each member owns one. In a group of four, two members
share one. The commit history must agree with this table.

| Subsystem | Owner |
|---|---|
| Buffering and lines (`lines.asm`) | Yuan |
| Matching (`match.asm`) | Renz |
| Formatting and flags (`fmt.asm`, `args.asm`, the tests you add) | Eusef, JP |

## Quirks and Issues

Complete this section before the Week 3 progress report. The syllabus asks
for documentation of quirks and issues with the complete implementation.
One entry per item. State what happens, what causes it, and what the group
did about it.

### Known issues

- **The Git for Windows grep fails the oracle pass locally.** Locally,
  `make check` reports hundreds of failures, but the CI on Ubuntu passes all
  1345 checks. The cause is that Git for Windows ships GNU grep 3.0, which
  often aborts with status 134 and leaves a `grep.exe.stackdump`. With
  `-F -w` it also matches inside words: `grep -F -w e` selects
  `the cat sat`, while plain `grep -w e` does not. rengrep's output is the
  correct one in those cases. We treat the Ubuntu CI run as the result that
  counts. On Windows we check `contract_test`, which does not use grep, and
  we compare suspicious `-w` cells against grep without `-F`.
- **PowerShell drops an empty pattern.** In Windows PowerShell 5.1,
  `.\rengrep.exe "" file` passes no pattern argument at all, so rengrep
  prints its usage line and exits 2. This is the shell, not the parser. We
  run empty-pattern cases from Git Bash, as the README's run instructions
  already say.

### Quirks

- **`-c` ignores `-n`.** When `-c` is set, the driver prints only the count,
  and grep does the same. Combining the two flags is accepted, but the line
  numbers never appear.
- **`-c -v` with an empty pattern prints nothing.** grep prints no `0` in
  this one case, so the driver does not either. Adding `-w` brings the count
  back, because an empty pattern matches no whole word. This lives in
  `driver.c`, so we left it as provided.
- **A CR stays part of the line.** `index_lines` splits only on `0x0A`, so a
  CRLF file's lines keep their trailing `\r`. grep does the same. `-w`
  treats the `\r` as a non-word byte, so `CAT\r` is still a whole-word
  match.
- **Windows output ends lines with `\r\n`.** The Windows C runtime writes
  `stdout` in text mode. `run_tests.sh` drops a CR before each newline
  before it compares, so the extra `\r` does not cause a failure.
- **`-i` folds ASCII only.** Only `A`-`Z` are folded. That is what grep does
  under `LC_ALL=C`, which is how the oracle runs, so bytes above 127
  compare exactly.
- **`max` is compared unsigned in `index_lines`.** A negative capacity
  would be read as a very large one. The driver always passes `len + 1`, so
  this never happens. We noted it here instead of adding a check that the
  contract does not ask for.
