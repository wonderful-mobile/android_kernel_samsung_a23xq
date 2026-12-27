// AArch64 Linux, read the same KGSL property used by the graphics stack.
.global _start
_start:
 mov x0, #-100
 adr x1, device
 mov x2, #0
 mov x3, #0
 mov x8, #56
 svc #0
 tbnz x0, #63, failed
 sub sp, sp, #32
 mov x3, #0x25
 str x3, [sp]
 add x3, sp, #24
 str x3, [sp,#8]
 mov x3, #4
 str x3, [sp,#16]
 mov x1,#0x0902
 movk x1,#0xc018,lsl #16
 mov x2, sp
 mov x8, #29
 svc #0
 tbnz x0, #63, failed
 mov x0, #1
 add x1, sp,#24
 mov x2, #4
 mov x8, #64
 svc #0
 mov x0, #0
 b exit
failed:
 neg x0, x0
exit:
 mov x8, #93
 svc #0
device:
 .asciz "/dev/kgsl-3d0"
