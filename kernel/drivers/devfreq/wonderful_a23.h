/* SPDX-License-Identifier: GPL-2.0-only */
/* Built into devfreq.c only for the A23 port. Do not change the vendor KMI. */
#define A23_GPU_NAME "5900000.qcom,kgsl-3d0"
static bool a23_boost_enabled;
static atomic64_t a23_boost_requests = ATOMIC64_INIT(0);

static ssize_t wonderful_boost_show(struct device *dev,
				   struct device_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%u\n", READ_ONCE(a23_boost_enabled));
}

static ssize_t wonderful_boost_store(struct device *dev,
				    struct device_attribute *attr,
				    const char *buf, size_t count)
{
	struct devfreq *df = to_devfreq(dev);
	bool enabled;

	if (kstrtobool(buf, &enabled))
		return -EINVAL;
	mutex_lock(&df->lock);
	WRITE_ONCE(a23_boost_enabled, enabled);
	mutex_unlock(&df->lock);
	return count;
}
static DEVICE_ATTR_RW(wonderful_boost);

static ssize_t wonderful_boost_requests_show(struct device *dev,
					    struct device_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%lld\n", atomic64_read(&a23_boost_requests));
}
static DEVICE_ATTR_RO(wonderful_boost_requests);

static umode_t a23_gpu_visible(struct kobject *kobj, struct attribute *attr, int n)
{
	return !strcmp(kobject_name(kobj), A23_GPU_NAME) ? attr->mode : 0;
}

static struct attribute *a23_gpu_attrs[] = {
	&dev_attr_wonderful_boost.attr,
	&dev_attr_wonderful_boost_requests.attr,
	NULL,
};
static const struct attribute_group a23_gpu_group = {
	.attrs = a23_gpu_attrs,
	.is_visible = a23_gpu_visible,
};

/* Raise a held mid-load target by one existing OPP. Never undo a governor
 * downshift. The range clamp and the KGSL cooling limits still run afterwards.
 */
static unsigned long a23_gpu_target(struct devfreq *df, unsigned long target,
				    unsigned long floor, unsigned long ceiling)
{
	const struct devfreq_dev_status *s = &df->last_status;
	unsigned long next = ULONG_MAX;
	unsigned int i;
	u64 pct;

	if (!READ_ONCE(a23_boost_enabled) ||
	    strcmp(dev_name(&df->dev), A23_GPU_NAME) ||
	    strcmp(df->governor->name, "msm-adreno-tz") ||
	    atomic_read(&df->suspend_count) || !s->total_time ||
	    target != s->current_frequency || target < floor ||
	    target >= ceiling || target >= 770000000)
		return target;

	pct = mul_u64_u64_div_u64(s->busy_time, 100, s->total_time);
	if (pct < 40 || pct >= 90)
		return target;
	for (i = 0; i < df->max_state; i++) {
		unsigned long candidate = df->freq_table[i];

		if (candidate > target && candidate < next)
			next = candidate;
	}
	if (next > ceiling || next > 770000000)
		return target;
	atomic64_inc(&a23_boost_requests);
	return next;
}
