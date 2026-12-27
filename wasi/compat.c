/*
 * POSIX functions that GNU sed needs and wasi-libc does not provide.
 *
 * Files in a Lodebear WASI guest belong to the host. The guest sees no owner,
 * no group and no permission bits, and it cannot set them.
 */

#include <errno.h>
#include <sys/stat.h>

/* The file creation mask. The host decides the permissions of a new file, so
 * there is nothing to store. */
mode_t umask(mode_t mask) {
	(void)mask;
	return 022;
}

/* chmod() on an open file. libc fails with ENOSYS because WASI cannot set
 * permission bits. A program that copies the mode of a file to its new version
 * would report an error for every file, so treat that one case as success.
 * The build script passes --wrap=fchmod to the linker: calls to fchmod() come
 * here, and __real_fchmod() is the function in libc. */
int __real_fchmod(int fd, mode_t mode);

int __wrap_fchmod(int fd, mode_t mode) {
	int result = __real_fchmod(fd, mode);

	return result == -1 && errno == ENOSYS ? 0 : result;
}
