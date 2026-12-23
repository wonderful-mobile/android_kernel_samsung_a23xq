/* SPDX-License-Identifier: GPL-2.0 */
#ifndef _LINUX_WONDERFUL_CTL_H
#define _LINUX_WONDERFUL_CTL_H

#include <linux/types.h>

/*
 * Root-only prctl supercall interface for Wonderful Kernel Manager.
 * Non-root callers fall straight through to stock prctl() (-EINVAL).
 */
#define WONDERFUL_PRCTL_MAGIC		0x574E4446 /* "WNDF" */
#define WONDERFUL_PING_REPLY		0x574E4401

#define WONDERFUL_CMD_PING		0
#define WONDERFUL_CMD_BUILD_INFO	1
#define WONDERFUL_CMD_VOLT_LIST		2
#define WONDERFUL_CMD_VOLT_GET_ALL	3
#define WONDERFUL_CMD_VOLT_SET		4
#define WONDERFUL_CMD_FV_TABLE		5

long wonderful_handle_prctl(unsigned long cmd, unsigned long arg1,
			    unsigned long arg2, unsigned long arg3);

#endif /* _LINUX_WONDERFUL_CTL_H */
