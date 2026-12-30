"""Check distribution artifact identity, integrity and pinned signing certificates.

This parses certificate bytes in the Android v2/v3 signing block, not a
cryptographic signature verification. The CI job separately runs apksigner verify.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import zipfile


def u16(b, i):
    return struct.unpack_from('<H', b, i)[0]


def u32(b, i):
    return struct.unpack_from('<I', b, i)[0]


def u8len(b, i):
    x = b[i]
    return ((x & 0x7f) << 8 | b[i + 1], i + 2) if x & 0x80 else (x, i + 1)


def u16len(b, i):
    x = u16(b, i)
    return ((x & 0x7fff) << 16 | u16(b, i + 2), i + 4) if x & 0x8000 else (x, i + 2)


def manifest_metadata(data):
    if u16(data, 0) != 3:
        raise ValueError('Expected compiled Android binary XML')
    i = u16(data, 2)
    strings, result = [], {}
    while i < len(data):
        typ, hs, size = u16(data, i), u16(data, i + 2), u32(data, i + 4)
        if size < hs or not 0 < size <= len(data) - i:
            raise ValueError('Invalid XML chunk')
        if typ == 1:
            count, flags, start = u32(data, i + 8), u32(data, i + 16), u32(data, i + 20)
            for k in range(count):
                off = i + start + u32(data, i + hs + 4*k)
                if flags & 0x100:
                    _, off = u8len(data, off)
                    n, off = u8len(data, off)
                    strings.append(data[off:off+n].decode('utf-8'))
                else:
                    n, off = u16len(data, off)
                    strings.append(data[off:off+n*2].decode('utf-16-le'))
        elif typ == 0x0102:
            ext = i + hs
            name = strings[u32(data, ext+4)]
            if name in ('manifest', 'uses-sdk'):
                start, sz, count = u16(data,ext+8),u16(data,ext+10),u16(data,ext+12)
                attrs = {}
                for k in range(count):
                    a=ext+start+sz*k
                    key, raw, datatype, val=u32(data,a+4),u32(data,a+8),data[a+15],u32(data,a+16)
                    attrs[strings[key]]=strings[raw] if raw!=0xffffffff else strings[val] if datatype==3 else val
                keys = ('package','versionName','versionCode','compileSdkVersion') if name=='manifest' else ('minSdkVersion','targetSdkVersion')
                result.update({k:attrs[k] for k in keys if k in attrs})
        i += size
    if not all(k in result for k in ('package','versionName','versionCode')):
        raise ValueError('Missing manifest identity')
    return result


def lp(data, i=0):
    n = u32(data, i)
    end = i+4+n
    if n == 0 or end > len(data):
        raise ValueError('Malformed signing block length')
    return data[i+4:end], end


def signing_certificates(apk):
    with apk.open('rb') as f:
        f.seek(-min(apk.stat().st_size, 65557), 2)
        tail=f.read()
        i=tail.rfind(b'PK\x05\x06')
        if i<0: raise ValueError('Missing ZIP directory')
        central=u32(tail,i+16)
        f.seek(central-24)
        size,magic=struct.unpack('<Q16s',f.read(24))
        if magic != b'APK Sig Block 42' or not 24 <= size <= 16*1024*1024:
            raise ValueError('Expected bounded APK signing block')
        f.seek(central-size-8)
        block=f.read(size+8)
    if struct.unpack_from('<Q',block)[0] != size:
        raise ValueError('Mismatched APK signing block size')
    i=8
    schemes={}
    while i < len(block)-24:
        n=struct.unpack_from('<Q',block,i)[0]
        if n<4 or i+8+n>len(block)-24:
            raise ValueError('Invalid APK signing pair')
        typ=u32(block,i+8)
        data=block[i+12:i+8+n]
        i+=8+n
        if typ not in (0x7109871a,0xf05368c0,0x1b93ad61):
            continue
        signers,_=lp(data)
        position=0
        cert_hashes=[]
        while position<len(signers):
            signer,position=lp(signers,position)
            signed,_=lp(signer)
            _,off=lp(signed)
            certs,_=lp(signed,off)
            cert,_=lp(certs)
            cert_hashes.append(hashlib.sha256(cert).hexdigest())
        schemes[hex(typ)]=cert_hashes
    if not schemes:
        raise ValueError('No v2/v3 APK certificate')
    return schemes


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('apk',type=Path)
    parser.add_argument('--version',required=True)
    parser.add_argument('--code',required=True,type=int)
    parser.add_argument('--certificate',required=True)
    parser.add_argument('--package',default='com.mvt.musicstation.mvt_music_station')
    args=parser.parse_args()
    with zipfile.ZipFile(args.apk) as z:
        bad=z.testzip()
        if bad is not None:
            raise ValueError('APK CRC failed: '+bad)
        metadata=manifest_metadata(z.read('AndroidManifest.xml'))
        metadata['zip_entries']=len(z.infolist())
    expected={'package':args.package,'versionName':args.version,'versionCode':args.code}
    for k,v in expected.items():
        if metadata[k] != v:
            raise ValueError('APK metadata mismatch for '+k)
    schemes=signing_certificates(args.apk)
    if any(hashes != [args.certificate.lower()] for hashes in schemes.values()):
        raise ValueError('Unexpected certificate or multiple signers')
    h=hashlib.sha256()
    with args.apk.open('rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''):
            h.update(chunk)
    metadata.update({'zip_crc':'OK','size_bytes':args.apk.stat().st_size,
                     'apk_sha256':h.hexdigest(),'certificate_sha256':args.certificate.lower(),
                     'signing_schemes':schemes})
    print(json.dumps(metadata,indent=2))


if __name__=='__main__':
    main()
