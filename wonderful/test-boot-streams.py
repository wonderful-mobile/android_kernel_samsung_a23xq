"""Exercise Blair's boot handoff against the actual SM-A236E register trace."""
from pathlib import Path
import tempfile
import subprocess

source = (Path(__file__).resolve().parents[1] /
          'kernel/drivers/iommu/arm/arm-smmu/arm-smmu.c').read_text()
start = source.index('static bool blair_boot_streams(')
stop = source.index('static int arm_smmu_device_cfg_probe(', start)
code = r"""
#include <stdint.h>
#include <stdlib.h>
#include <stdbool.h>
#include <stdio.h>
#include <assert.h>
#include <errno.h>
#include <string.h>
typedef uint32_t u32, __be32;
typedef uint16_t u16;
#define ARRAY_SIZE(a) (sizeof(a)/sizeof(a[0]))
#define ARM_SMMU_SMR_ID 0xffff
#define ARM_SMMU_SMR_MASK 0xffff0000u
#define ARM_SMMU_SMR_VALID 0x80000000u
#define ARM_SMMU_S2CR_EXIDVALID 0x400
#define ARM_SMMU_S2CR_CBNDX 0xff
#define ARM_SMMU_S2CR_TYPE 0x30000
#define ARM_SMMU_S2CR_PRIVCFG 0x3000000
#define ARM_SMMU_OPT_MULTI_MATCH_HANDOFF_SMR 2
#define ARM_SMMU_OPT_SKIP_INIT 1
#define ARM_SMMU_FEAT_EXIDS 1
#define ARM_SMMU_GR0_SMR(x) (x)
#define ARM_SMMU_GR0_S2CR(x) (64+(x))
#define FIELD_GET(m,v) (((v)&(m))>>__builtin_ctz(m))
#define arm_smmu_gr0_read(s,i) regs[i]
#define of_device_is_compatible(n,x) ((n)&&!strcmp(x,"qcom,qsmmu-v500"))
#define bitmap_set(map,i,n) (map[i]=1)
#define dev_info(...)
#define dev_dbg(...)
#define of_get_property(...) dt
#define of_property_count_elems_of_size(...) 1
#define of_read_number(x,n) (*(x))
#define kcalloc(a,b,c) calloc(a,b)
#define kfree free
static bool blair_defer_match=true,disable_bypass=true;
static u32 regs[128],dt[2]={0x820,2};
struct device {int of_node;};
struct arm_smmu_smr {unsigned mask,id; bool valid,used,pinned;};
struct arm_smmu_device {
 unsigned options,features,num_mapping_groups,num_context_banks,phys_addr;
 struct device *dev;
 struct arm_smmu_smr smrs[53];
 struct {void *group; unsigned count,type,privcfg,cbndx,pinned;} s2crs[53];
 unsigned context_map[48];
};
""" + source[start:stop] + r"""
int main(void) {
 struct device dev={1};
 struct arm_smmu_device s={1,0,53,48,0xc600000,&dev};
 u32 ids[]={0x20,0x40,0xe0,0x60,0x20820};
 for(int i=0;i<5;i++) {regs[i]=0x80000000u|ids[i]; regs[64+i]=i?i-1:0;}
 assert(blair_boot_streams(&s));
 for(int i=1;i<=3;i++) for(int j=0;j<32;j++) for(int a=i;a<128;a+=64) {
  regs[a]^=1u<<j; assert(!blair_boot_streams(&s)); regs[a]^=1u<<j;
 }
 assert(!arm_smmu_handoff_cbs(&s));
 assert(!s.smrs[0].used);
 for(int i=1;i<=4;i++){
  assert(s.smrs[i].used && s.smrs[i].valid && s.s2crs[i].pinned);
  assert(s.smrs[i].id==(ids[i]&65535) && s.s2crs[i].cbndx==i-1);
  assert(s.context_map[i-1] && !s.s2crs[i].type);
 }
 for(int i=5;i<53;i++) assert(!s.smrs[i].used);
 s.phys_addr++; assert(!blair_boot_streams(&s)); s.phys_addr--;
 s.features=1; assert(!blair_boot_streams(&s)); s.features=0;
 s.options=0; assert(!blair_boot_streams(&s)); s.options=1;
 disable_bypass=false; assert(!blair_boot_streams(&s));
 puts("192 register mutations rejected, four pinned mappings and guard checks passed");
}
"""
with tempfile.TemporaryDirectory() as d:
    exe = Path(d)/'check'
    subprocess.run(['cc','-std=c11','-Wall','-Werror','-x','c','-','-o',exe],
                   input=code,text=True,check=True)
    subprocess.run([exe],check=True)
