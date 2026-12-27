/* sys/stat.h for WASI: declares umask(), which wasi-libc leaves out because
 * WASI has no file creation mask. wasi/compat.c implements it. */
#ifndef LODEBEAR_WASI_SYS_STAT_H
#define LODEBEAR_WASI_SYS_STAT_H

#include_next <sys/stat.h>

mode_t umask(mode_t);

#endif
