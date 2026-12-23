// SPDX-License-Identifier: GPL-2.0
/*
 * Root-only prctl supercall for Wonderful Kernel build metadata on Galaxy A23 5G (a23xq).
 * Exposes signed build_info strictly to UID 0 + CAP_SYS_ADMIN without adding
 * detectable /sys or /proc entries visible to unprivileged apps.
 */
#include <linux/capability.h>
#include <linux/cred.h>
#include <linux/errno.h>
#include <linux/kernel.h>
#include <linux/string.h>
#include <linux/uaccess.h>
#include <linux/uidgid.h>
#include <linux/wonderful_ctl.h>

#if defined(__has_include)
#if __has_include("wonderful_build_info.h")
#include "wonderful_build_info.h"
#endif
#endif

#ifndef WONDERFUL_BUILD_INFO_STR
#define WONDERFUL_BUILD_INFO_STR \
	"version=0.9.0\n" \
	"channel=beta\n" \
	"developer=Phapoom Saksri\n" \
	"github=blueskychan-dev\n" \
	"device=a23xq\n"
#endif

static long copy_str_to_user(const char *src, size_t len,
			     char __user *ubuf, size_t ulen)
{
	size_t out_len;

	if (!ubuf || ulen == 0)
		return -EINVAL;

	out_len = min(len, ulen - 1);
	if (copy_to_user(ubuf, src, out_len))
		return -EFAULT;
	if (put_user('\0', ubuf + out_len))
		return -EFAULT;

	return (long)out_len;
}

long wonderful_handle_prctl(unsigned long cmd, unsigned long arg1,
			    unsigned long arg2, unsigned long arg3)
{
	if (!uid_eq(current_uid(), GLOBAL_ROOT_UID) || !capable(CAP_SYS_ADMIN))
		return -EINVAL;

	switch (cmd) {
	case WONDERFUL_CMD_PING:
		return WONDERFUL_PING_REPLY;

	case WONDERFUL_CMD_BUILD_INFO:
		return copy_str_to_user(WONDERFUL_BUILD_INFO_STR,
					sizeof(WONDERFUL_BUILD_INFO_STR) - 1,
					(char __user *)arg1, (size_t)arg2);

	case WONDERFUL_CMD_VOLT_LIST:
	case WONDERFUL_CMD_VOLT_GET_ALL:
	case WONDERFUL_CMD_VOLT_SET:
	case WONDERFUL_CMD_FV_TABLE:
		return -ENODEV;

	default:
		return -EINVAL;
	}
}
