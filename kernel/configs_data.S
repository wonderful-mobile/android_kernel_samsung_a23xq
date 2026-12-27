/* SPDX-License-Identifier: GPL-2.0-or-later */
/* Keep the markers adjacent to the payload for scripts/extract-ikconfig. */
	.section .rodata, "a"
	.ascii "IKCFG_ST"
	.global kernel_config_data
kernel_config_data:
	.incbin "kernel/config_data.gz"
	.global kernel_config_data_end
kernel_config_data_end:
	.ascii "IKCFG_ED"
