"""Run the driver's Blair guards and attach path against mock SMMU registers."""
from pathlib import Path
import subprocess
import tempfile

directory = Path(__file__).resolve().parents[1] / "kernel/drivers/iommu/arm/arm-smmu"
src = (directory / "arm-smmu.c").read_text()
hdr = (directory / "arm-smmu.h").read_text()


def extract(signature):
    start = src.index("static " + signature + "(")
    return src[start:src.index("\n}", start) + 2] + "\n"


code = r"""
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdbool.h>
#include <string.h>
typedef uint32_t u32;
typedef uint8_t u8;
#define BIT(n) (1u<<(n))
#define GENMASK(h,l) ((~0u<<(l)) & (~0u>>(31-(h))))
#define FIELD_PREP(m,v) (((u32)(v)<<__builtin_ctz(m)) & (m))
#define ARM_SMMU_FEAT_EXIDS 1
#define ARM_SMMU_DOMAIN_BYPASS 1
#define S2CR_PRIVCFG_DEFAULT 0
enum arm_smmu_s2cr_type {S2CR_TYPE_TRANS,S2CR_TYPE_BYPASS,S2CR_TYPE_FAULT};
struct arm_smmu_smr {bool valid; unsigned id,mask;};
struct arm_smmu_s2cr {bool pinned; enum arm_smmu_s2cr_type type; unsigned cbndx,privcfg;};
struct device {bool of_node;};
struct arm_smmu_device;
struct implementation {void (*write_s2cr)(struct arm_smmu_device *, int);};
struct arm_smmu_device {
 struct device *dev; unsigned options,features;
 struct arm_smmu_s2cr *s2crs; struct arm_smmu_smr *smrs;
 struct implementation *impl;
};
struct arm_smmu_domain {struct arm_smmu_device *smmu; struct {int cbndx;} cfg; int stage;};
struct arm_smmu_master_cfg;
struct iommu_fwspec;
static bool blair_defer_match, disable_bypass;
#define of_device_is_compatible(n,s) ((n) && !strcmp(s,"qcom,qsmmu-v500"))
#define for_each_cfg_sme(c,f,i,j) for(i=0,j=0;i<1;i++)
#define mutex_lock(x) ((void)0)
#define mutex_unlock(x) ((void)0)
static u32 registers[4096], trace[10], count;
#define arm_smmu_gr0_read(s,addr) registers[addr]
#define arm_smmu_gr0_write(s,addr,v) do {trace[count++]=(addr); registers[addr]=(v);} while(0)
#define wmb() (trace[count++]=0)
static void custom(struct arm_smmu_device *s, int idx) {assert(0);}
"""
for line in hdr.splitlines():
    if line.startswith("#define ARM_SMMU_") and line.split()[1].startswith((
        "ARM_SMMU_GR0_SMR(", "ARM_SMMU_GR0_S2CR(", "ARM_SMMU_GR0_sCR0",
        "ARM_SMMU_sCR0_", "ARM_SMMU_SMR_", "ARM_SMMU_S2CR_", "ARM_SMMU_OPT_SKIP_INIT"
    )):
        code += line + "\n"
for name in ("void arm_smmu_write_smr", "void arm_smmu_write_s2cr",
             "bool blair_initial_match", "bool blair_can_defer_match",
             "int arm_smmu_domain_add_master"):
    code += extract(name)

code += r"""
int main(void) {
 struct device dev;
 struct implementation impl;
 struct arm_smmu_s2cr s2;
 struct arm_smmu_smr smr = {.id=0x148, .mask=2};
 struct arm_smmu_device s = {.dev=&dev,.s2crs=&s2,.impl=&impl};
 struct arm_smmu_domain dom = {.smmu=&s, .cfg.cbndx=12};
 unsigned deferred=0;
 for (unsigned i=0; i < (1u<<14); i++) {
  blair_defer_match=!(i&1);
  disable_bypass=!(i&2);
  s.options=(i&4)?0:ARM_SMMU_OPT_SKIP_INIT;
  s.features=(i&8)?ARM_SMMU_FEAT_EXIDS:0;
  impl.write_s2cr=(i&16)?custom:NULL;
  s.smrs=(i&32)?NULL:&smr;
  smr.valid=!(i&64);
  s2.pinned=!!(i&128);
  s2.type=(i&256)?S2CR_TYPE_TRANS:S2CR_TYPE_FAULT;
  dev.of_node=!(i&512);
  registers[ARM_SMMU_GR0_sCR0]=((i&1024)?0:ARM_SMMU_sCR0_USFCFG)
     | ((i&2048)?ARM_SMMU_sCR0_CLIENTPD:0)
     | ((i&4096)?ARM_SMMU_sCR0_EXIDENABLE:0);
  registers[ARM_SMMU_GR0_SMR(0)]=(i&8192)?ARM_SMMU_SMR_VALID:0;
  bool defer=blair_can_defer_match(&s,0);
  assert(defer == (i==0));
  deferred+=defer;
 }
 assert(deferred==1 && count==0);
 blair_defer_match=disable_bypass=dev.of_node=smr.valid=true;
 s.options=ARM_SMMU_OPT_SKIP_INIT; s.features=0; s.smrs=&smr; s.impl=NULL;
 registers[ARM_SMMU_GR0_sCR0]=ARM_SMMU_sCR0_USFCFG;
 for (int i=0; i<2; ++i) {
  dom.stage=i;
  registers[ARM_SMMU_GR0_SMR(0)]=0;
  s2=(struct arm_smmu_s2cr){.type=S2CR_TYPE_FAULT};
  count=0;
  assert(blair_can_defer_match(&s,0));
  assert(!arm_smmu_domain_add_master(&dom,NULL,NULL));
  assert(count==3 && trace[0]==ARM_SMMU_GR0_S2CR(0) && trace[1]==0 &&
         trace[2]==ARM_SMMU_GR0_SMR(0));
  assert(registers[trace[0]]==((u32)i<<16 | 0x30c));
  assert(registers[trace[2]]==(ARM_SMMU_SMR_VALID | 0x20148));
  assert(!arm_smmu_domain_add_master(&dom,NULL,NULL) && count==3);
  s2.type=S2CR_TYPE_FAULT;
  assert(!arm_smmu_domain_add_master(&dom,NULL,NULL) && count==4);
  assert(trace[3]==ARM_SMMU_GR0_S2CR(0));
 }
 puts("16384 guard combinations passed. Both domain types retained. Ordering, shared attach and existing match passed.");
}
"""
with tempfile.TemporaryDirectory() as tmp:
    binary = Path(tmp) / "test"
    subprocess.run(["cc", "-std=c11", "-Wall", "-Werror", "-x", "c", "-", "-o", binary],
                   input=code, text=True, check=True)
    subprocess.run([binary], check=True)
