/* 512-byte AMD SVM smoke test for QEMU/SeaBIOS. No OS or disk writes.
 * Port 0xe9 traces boot, SVM, nested paging, VMRUN, exit code and L2 AL.
 */
start:
.code16
cli
xor %ax,%ax
mov %ax,%ds
mov %ax,%es
cld
mov $0xe9,%dx
mov $'B',%al
out %al,%dx
mov $0x80000001,%eax
cpuid
mov $0xe9,%dx
test $4,%ecx
jz fail
mov $'S',%al
out %al,%dx
mov $0x8000000a,%eax
cpuid
test $1,%edx
mov $0xe9,%dx
jz fail
mov $'N',%al
out %al,%dx
lgdt 0x7c00+gdtr-start
mov %cr0,%eax
or $1,%al
mov %eax,%cr0
ljmp $8,$0x7c00+protected-start
fail:
mov $'F',%al
out %al,%dx
mov $0xf4,%dx
xor %al,%al
out %al,%dx
hlt
.balign 8
gdt:
.quad 0,0x00cf9b000000ffff,0x00cf93000000ffff
gdtr:
.word 23
.long 0x7c00+gdt-start
.code32
protected:
mov $16,%ax
mov %ax,%ds
mov %ax,%es
mov %ax,%ss
mov $0x7000,%esp
/* Optional virtio-gpu-gl-pci at 00:04.0. Check the modern common config
 * in QEMU BAR4, page zero of device_feature, for VIRTIO_GPU_F_VIRGL.
 * The test machine has 128 MiB RAM and the BAR must fit below 4 GiB. */
mov $0x80002000,%eax
call pci_read
cmp $0x10501af4,%eax
jne cpu_test
mov $0x80002024,%eax
call pci_read
test %eax,%eax
jnz cpu_test
mov $0x80002020,%eax
call pci_read
and $0xfffffff0,%eax
cmp $0x08000000,%eax
jb cpu_test
movl $0,(%eax)
testl $1,4(%eax)
jz cpu_test
mov $0xe9,%dx
mov $'G',%al
out %al,%dx
cpu_test:
/* Reserve two zeroed pages below conventional memory's upper limit:
 * VM_HSAVE_PA at 64 KiB, VMCB at 68 KiB. */
mov $0x10000,%edi
mov $2048,%ecx
xor %eax,%eax
rep stosl
mov $0xc0000080,%ecx
rdmsr
or $0x1000,%eax
wrmsr
mov $0xc0010117,%ecx
mov $0x10000,%eax
xor %edx,%edx
wrmsr
mov $0xe9,%dx
mov $'V',%al
out %al,%dx
mov $0x11000,%ebx
/* Intercept HLT and VMRUN. ASID 1. */
movl $0x1000000,0xc(%ebx)
movl $1,0x10(%ebx)
movl $1,0x58(%ebx)
/* Real-mode CS and SS, EFER.SVME, CR0, DR7, DR6, RFLAGS and RIP. */
movl $0x9b0000,0x410(%ebx)
movl $0x930000,0x420(%ebx)
movl $0xffff,0x414(%ebx)
movl $0xffff,0x424(%ebx)
movl $0x1000,0x4d0(%ebx)
movl $0x10,0x558(%ebx)
movl $0x400,0x560(%ebx)
movl $0xffff0ff0,0x568(%ebx)
movl $2,0x570(%ebx)
movl $0x7c00+guest-start,0x578(%ebx)
mov %ebx,%eax
vmrun %eax
mov $0xe9,%dx
/* EXITCODE must be 0x78 (HLT), saved RAX must contain the L2 marker. */
mov 0x70(%ebx),%eax
out %al,%dx
cmp $0x78,%eax
jne finish
cmpl $0,0x74(%ebx)
jne finish
mov 0x5f8(%ebx),%eax
out %al,%dx
finish:
mov $0xf4,%dx
xor %al,%al
out %al,%dx
hlt
pci_read:
mov $0xcf8,%dx
out %eax,%dx
mov $0xcfc,%dx
in %dx,%eax
ret
.code16
guest:
mov $'Y',%al
hlt
.org 510
.word 0xaa55
