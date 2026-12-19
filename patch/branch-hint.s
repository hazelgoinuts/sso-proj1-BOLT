## Check that --branch-hint puts the x86 branch-taken hint prefix (0x3E) on the
## conditional branches that the profile shows as likely taken in the final
## layout, and on no other branch.

# REQUIRES: system-linux

# RUN: llvm-mc -filetype=obj -triple x86_64-unknown-unknown %s -o %t.o
# RUN: link_fdata %s %t.o %t.fdata
# RUN: llvm-strip --strip-unneeded %t.o
# RUN: %clang %cflags %t.o -o %t.exe -Wl,-q -nostdlib

## Default threshold: branches taken in more than 80% of their executions.
# RUN: llvm-bolt %t.exe -o %t.t80 --data %t.fdata --reorder-blocks=none \
# RUN:   --branch-hint --print-branch-hint 2>&1 \
# RUN:   | FileCheck %s --check-prefixes=CHECK,T80
# RUN: llvm-objdump -d %t.t80 | FileCheck %s --check-prefix=OBJDUMP

## A lower threshold also hints the branch taken 60% of the time.
# RUN: llvm-bolt %t.exe -o %t.t50 --data %t.fdata --reorder-blocks=none \
# RUN:   --branch-hint --branch-hint-threshold=50 --print-branch-hint 2>&1 \
# RUN:   | FileCheck %s --check-prefixes=CHECK,T50

## The minimum count filters out branches that are rarely executed.
# RUN: llvm-bolt %t.exe -o %t.min --data %t.fdata --reorder-blocks=none \
# RUN:   --branch-hint --branch-hint-min-count=1000 --print-branch-hint 2>&1 \
# RUN:   | FileCheck %s --check-prefix=MINCNT

## The hint follows the final layout: once block reordering turns a hot taken
## edge into a fall-through, the reversed branch gets no hint.
# RUN: llvm-bolt %t.exe -o %t.tsp --data %t.fdata --reorder-blocks=ext-tsp \
# RUN:   --branch-hint --print-branch-hint 2>&1 \
# RUN:   | FileCheck %s --check-prefix=TSP

## The address map records a hinted branch at the address of its prefix: the
## entry of the loop branch stays at offset 6 and the next block moves by one
## byte.
# RUN: llvm-bolt %t.exe -o %t.bat --data %t.fdata --reorder-blocks=none \
# RUN:   --branch-hint --enable-bat
# RUN: llvm-bat-dump %t.bat --dump-all | FileCheck %s --check-prefix=BAT

## Without the option the output has no hints.
# RUN: llvm-bolt %t.exe -o %t.nohint --data %t.fdata --reorder-blocks=none
# RUN: llvm-objdump -d %t.nohint | FileCheck %s --check-prefix=NOHINT

# T80: BOLT-INFO: branch-hint: inserted 3 branch-taken hints covering 2890 of 2955 taken conditional branches in the profile (97.8%)
# T50: BOLT-INFO: branch-hint: inserted 4 branch-taken hints covering 2950 of 2955 taken conditional branches in the profile (99.8%)

# CHECK-LABEL: Binary Function "loop" after branch-hint
# CHECK:       cmpl %edi, %eax
# CHECK-NEXT:  ds
# CHECK-NEXT:  jne .Ltmp

# CHECK-LABEL: Binary Function "mostly" after branch-hint
# CHECK:       testl %edi, %edi
# T50-NEXT:    ds
# CHECK-NEXT:  je .Ltmp

# CHECK-LABEL: Binary Function "rare" after branch-hint
# CHECK:       testl %edi, %edi
# CHECK-NEXT:  js .Ltmp

# CHECK-LABEL: Binary Function "flip" after branch-hint
# CHECK:       cmpl $0x7, %edi
# CHECK-NEXT:  ds
# CHECK-NEXT:  jb .Ltmp

# CHECK-LABEL: Binary Function "ctc" after branch-hint
# CHECK:       cmpl $0x1, %edi
# CHECK-NEXT:  ds
# CHECK-NEXT:  jg target # TAILCALL

# OBJDUMP-LABEL: <loop>:
# OBJDUMP:       3e 75 {{..}} {{.*}}jne
# OBJDUMP-LABEL: <mostly>:
# OBJDUMP-NOT:   3e 74
# OBJDUMP-LABEL: <rare>:
# OBJDUMP-NOT:   3e 78
# OBJDUMP-LABEL: <flip>:
# OBJDUMP:       3e 72 {{..}} {{.*}}jb
# OBJDUMP-LABEL: <ctc>:
# OBJDUMP:       3e 7f {{..}} {{.*}}jg

# MINCNT: BOLT-INFO: branch-hint: inserted 1 branch-taken hints covering 1000 of 2955 taken conditional branches in the profile (33.8%)
# MINCNT-LABEL: Binary Function "loop" after branch-hint
# MINCNT:       cmpl %edi, %eax
# MINCNT-NEXT:  ds
# MINCNT-NEXT:  jne .Ltmp
# MINCNT-LABEL: Binary Function "flip" after branch-hint
# MINCNT:       cmpl $0x7, %edi
# MINCNT-NEXT:  jb .Ltmp

# TSP: BOLT-INFO: branch-hint: inserted 2 branch-taken hints covering 1900 of 1955 taken conditional branches in the profile (97.2%)
# TSP-LABEL: Binary Function "flip" after branch-hint
# TSP:       cmpl $0x7, %edi
# TSP-NEXT:  jae .LFT

# BAT:      BB mappings:
# BAT:      0x2 -> 0x2 hash
# BAT-NEXT: 0x6 -> 0x6 (branch)
# BAT-NEXT: 0x9 -> 0x8 hash

# NOHINT:     <loop>:
# NOHINT-NOT: {{^ *[0-9a-f]+: 3e 7}}

  .text

## Loop back edge, taken 1000 times out of 1010.
  .globl loop
  .type loop, %function
loop:
  xorl %eax, %eax
.Jloop_body:
  incl %eax
  cmpl %edi, %eax
.Jloop_br:
  jne .Jloop_body
# FDATA: 1 loop #.Jloop_br# 1 loop #.Jloop_body# 0 1000
# FDATA: 1 loop #.Jloop_br# 1 loop #.Jloop_exit# 0 10
.Jloop_exit:
  retq
  .size loop, .-loop

## Forward branch, taken 60 times out of 100.
  .globl mostly
  .type mostly, %function
mostly:
  testl %edi, %edi
.Jmostly_br:
  je .Jmostly_taken
# FDATA: 1 mostly #.Jmostly_br# 1 mostly #.Jmostly_taken# 0 60
# FDATA: 1 mostly #.Jmostly_br# 1 mostly #.Jmostly_ft# 0 40
.Jmostly_ft:
  incl %edi
.Jmostly_taken:
  movl %edi, %eax
  retq
  .size mostly, .-mostly

## Forward branch, taken 5 times out of 100.
  .globl rare
  .type rare, %function
rare:
  testl %edi, %edi
.Jrare_br:
  js .Jrare_taken
# FDATA: 1 rare #.Jrare_br# 1 rare #.Jrare_taken# 0 5
# FDATA: 1 rare #.Jrare_br# 1 rare #.Jrare_ft# 0 95
.Jrare_ft:
  incl %edi
.Jrare_taken:
  movl %edi, %eax
  retq
  .size rare, .-rare

## Forward branch over a cold block, taken 990 times out of 1000. Block
## reordering makes the hot successor the fall-through.
  .globl flip
  .type flip, %function
flip:
  cmpl $7, %edi
.Jflip_br:
  jb .Jflip_hot
# FDATA: 1 flip #.Jflip_br# 1 flip #.Jflip_hot# 0 990
# FDATA: 1 flip #.Jflip_br# 1 flip #.Jflip_cold# 0 10
.Jflip_cold:
  negl %edi
  addl $7, %edi
.Jflip_hot:
  movl %edi, %eax
  retq
  .size flip, .-flip

## Conditional tail call, taken 900 times out of 1000.
  .globl ctc
  .type ctc, %function
ctc:
  cmpl $1, %edi
.Jctc_br:
  jg target
# FDATA: 1 ctc #.Jctc_br# 1 target 0 0 900
# FDATA: 1 ctc #.Jctc_br# 1 ctc #.Jctc_ft# 0 100
.Jctc_ft:
  xorl %eax, %eax
  retq
  .size ctc, .-ctc

  .globl target
  .type target, %function
target:
  movl $1, %eax
  retq
  .size target, .-target

  .globl _start
  .type _start, %function
_start:
  movl $3, %edi
  call loop
  call mostly
  call rare
  call flip
  call ctc
  retq
  .size _start, .-_start
