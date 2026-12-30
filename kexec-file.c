/*
 * loads a kernel with kexec_file_load and jumps to it.
 *
 * usage: kexec-file <Image> <initramfs or -> <cmdline>
 *
 * the running kernel's devicetree is reused. passing a different one means the
 * older kexec_load syscall, which hangs on this machine.
 */
#include <fcntl.h>
#include <linux/kexec.h>
#include <linux/reboot.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	unsigned long flags = 0;
	int kfd, ifd = -1;

	if (argc != 4) {
		fprintf(stderr, "usage: %s <Image> <initramfs or -> <cmdline>\n", argv[0]);
		return 1;
	}

	kfd = open(argv[1], O_RDONLY);
	if (kfd < 0) {
		perror(argv[1]);
		return 1;
	}
	if (strcmp(argv[2], "-")) {
		ifd = open(argv[2], O_RDONLY);
		if (ifd < 0) {
			perror(argv[2]);
			return 1;
		}
	} else {
		flags |= KEXEC_FILE_NO_INITRAMFS;
	}

	if (syscall(SYS_kexec_file_load, kfd, ifd, strlen(argv[3]) + 1, argv[3], flags)) {
		perror("kexec_file_load");
		return 1;
	}

	sync();
	syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_KEXEC, NULL);
	perror("reboot");
	return 1;
}
