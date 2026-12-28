#!/usr/bin/env python3
"""Repack the private A23 6.1 diagnostic vendor_boot from pinned inputs."""
import argparse
import gzip
import hashlib
from pathlib import Path
import struct
import subprocess
import tempfile

BASE = '9e75facd72003563a22980d71162881233bbd089db0b44d68476defb3ec1821a'
SMMU = '7c9a021824a7d9e5432699c019923043beb2a8c1baf25e243439ba91622fa843'
# The exact modules checked against both KernelSU-Next images.
TRACE = '48bb95fc16e6cb1be02f7fe1f8f25f1a4fdf7b7ce39f7b2d481ec852df50dc4a'
NFC = 'ef91fc0fa5694ffcf4b13f904b32437d63d8d36b5156db1fec6a9c089c5cc667'
PAGE = 4096
def check(ok, what):
    if not ok:
        raise ValueError(what)

def rounded(n, page=PAGE):
    return (n + page - 1) // page * page

def records(blob):
    pos = 0
    names = set()
    while True:
        h = blob[pos:pos+110]
        check(h[:6] == b'070701', 'expected newc')
        size = int(h[54:62], 16)
        length = int(h[94:102], 16)
        name = blob[pos+110:pos+109+length].decode()
        check(name not in names and length and blob[pos+109+length] == 0, 'invalid CPIO entry')
        names.add(name)
        start = rounded(pos + 110 + length, 4)
        check(start+size <= len(blob), 'truncated CPIO')
        yield name, h, blob[start:start+size]
        pos = rounded(start+size, 4)
        if name == 'TRAILER!!!':
            check(not any(blob[pos:]), 'unexpected additional CPIO data')
            return

def append_record(buf, name, h, data):
    path = name.encode()+b'\0'
    buf.extend(h[:54]+b'%08X'%len(data)+h[62:94]+b'%08X'%len(path)+h[102:])
    buf.extend(path)
    buf.extend(bytes(-len(buf)%4))
    buf.extend(data)
    buf.extend(bytes(-len(buf)%4))

def parse(img):
    check(img[:16] == b'VNDRBOOT'+struct.pack('<II',3,PAGE), 'expected vendor_boot v3')
    size = struct.unpack_from('<I',img,24)[0]
    dtlen = struct.unpack_from('<I',img,2100)[0]
    dt = PAGE + rounded(size)
    check(img[dt:dt+4]==bytes.fromhex('d00dfeed') and dtlen==319958,'unexpected DTB')
    return gzip.decompress(img[PAGE:PAGE+size]), img[dt:dt+dtlen]

def rebuild(raw, smmu, nfc):
    orig = {name:(h,data) for name,h,data in records(raw)}
    target = 'lib/modules/arm_smmu.ko'
    check(hashlib.sha256(orig[target][1]).hexdigest()==SMMU, 'unknown SMMU')
    changes = {target:smmu}
    if nfc is not None:
        for path in ('lib/modules/modules.load','modules.load'):
            data = orig[path][1]
            check(data.endswith(b'sec_nfc.ko\n') and b'st21nfc' not in data,'unexpected module list')
            changes[path] = data+b'st21nfc.ko\n'
        dep='lib/modules/modules.dep'
        check(b'st21nfc.ko:' not in orig[dep][1], 'duplicate driver')
        changes[dep]=orig[dep][1].rstrip(b'\n')+b'\nst21nfc.ko:\n'
        name='lib/modules/st21nfc.ko'
        check(name not in orig,'already installed')
        changes[name]=nfc

    buf=bytearray()
    for key,(h,data) in orig.items():
        if key=='TRAILER!!!' and nfc is not None:
            ino=max(int(header[6:14],16) for header,_ in orig.values())+1
            tmpl=orig['lib/modules/sec_nfc.ko'][0]
            append_record(buf,name,tmpl[:6]+b'%08X'%ino+tmpl[14:],nfc)
        append_record(buf,key,h,changes.get(key,data))
    buf.extend(bytes(-len(buf)%512))
    result={k:(h,v) for k,h,v in records(bytes(buf))}
    check(result.keys()==orig.keys()|changes.keys(),'unexpected contents')
    for key,(h,data) in orig.items():
        nh,nd=result[key]
        check(nh[:54]==h[:54] and nh[62:]==h[62:] and nd==changes.get(key,data),key)
    check(all(result[k][1]==v for k,v in changes.items()),'changed data')
    print('Verified CPIO',len(result),'entries, changed',sorted(changes))
    return bytes(buf)

def build(args):
    base=args.base.read_bytes()
    check(hashlib.sha256(base).hexdigest()==BASE, 'unknown vendor_boot')
    def module(path, digest):
        data=path.read_bytes()
        check(hashlib.sha256(data).hexdigest() == digest, 'unverified module')
        check(data.startswith(b'\x7fELF') and data.endswith(b'~Module signature appended~\n'), 'signed module required')
        return data
    raw,dtb=parse(base)
    changed=rebuild(raw,module(args.smmu, TRACE),module(args.nfc, NFC) if args.nfc else None)
    ramdisk=gzip.compress(changed,compresslevel=6,mtime=0)
    data=bytearray(base[:PAGE])
    struct.pack_into('<I',data,24,len(ramdisk))
    for piece in [ramdisk,dtb]:
        data.extend(piece)
        data.extend(bytes(-len(data)%PAGE))
    with tempfile.TemporaryDirectory(dir=args.output.parent) as d:
        output=Path(d)/'vendor_boot.img'
        output.write_bytes(data)
        subprocess.run(['avbtool','add_hash_footer','--image',output,'--partition_size',str(len(base)),
                        '--partition_name','vendor_boot','--algorithm','SHA256_RSA4096',
                        '--hash_algorithm','sha256','--key',args.key],check=True)
        subprocess.run(['avbtool','verify_image','--image',output,'--key',args.key],check=True)
        img=output.read_bytes()
        check(len(img)==len(base) and img[:len(data)]==data, 'image mismatch')
        check(parse(img)==(changed,dtb),'readback failure')
        with args.output.open('xb') as f:
            f.write(img)
        print('Verified',args.output,hashlib.sha256(img).hexdigest())

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    for arg in ('base','smmu','key','output'):
        parser.add_argument('--'+arg,required=True,type=Path)
    parser.add_argument('--nfc',type=Path)
    build(parser.parse_args())
