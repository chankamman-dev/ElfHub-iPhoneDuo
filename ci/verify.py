"""Inspect the actual unsigned payload, including LC_BUILD_VERSION, on Windows or macOS."""
import hashlib, json, plistlib, struct, sys, zipfile
from pathlib import Path

ipa=Path(sys.argv[1])
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None
    files=z.namelist()
    root='Payload/ElfHub.app/'
    assert all(p.startswith('Payload/') and '..' not in p.split('/') for p in files)
    assert not any(x.endswith(('.p12','.mobileprovision','.arc','.mes','.key')) or '_CodeSignature' in x for x in files)
    plist=plistlib.loads(z.read(root+'Info.plist'))
    assert plist['CFBundleIdentifier']=='io.github.elfhub' and plist['DTSDKName']=='iphoneos27.2'
    assert plist['MinimumOSVersion']=='16.0' and not plist.get('UIRequiresFullScreen')
    assert len(plist['UISupportedInterfaceOrientations'])==4
    assert 'UIApplicationSceneManifest' in plist
    assert root+'Assets.car' in files and 'CFBundleIcons' in plist
    binary=z.read(root+plist['CFBundleExecutable'])
    assert struct.unpack_from('<II',binary)==(0xfeedfacf,0x100000c)
    offset=32
    commands={}
    for _ in range(struct.unpack_from('<I',binary,16)[0]):
        cmd,size=struct.unpack_from('<II',binary,offset)
        commands[cmd]=binary[offset:offset+size]
        offset+=size
    platform,minimum,sdk=struct.unpack_from('<III',commands[0x32],8)
    assert (platform,minimum,sdk)==(2,16<<16,(27<<16)+(2<<8))
    assert 0x1d not in commands, 'unexpected embedded code signature'
    res=root+'ElfData/'
    assert not any(p.startswith(root+'Resources/') for p in files)
    rows=json.loads(z.read(res+'Catalog.json'))
    assert len(rows)==44 and all(res+g['coverResName']+'.webp' in files for g in rows)
    assert z.getinfo(res+'CJK.otf').file_size>10000000
    assert res+'Licenses/GPL-2.0' in files and res+'Licenses/Noto' in files
    print({k:plist[k] for k in ('CFBundleIdentifier','CFBundleVersion','CFBundleShortVersionString','MinimumOSVersion','DTSDKName')})
    print(f'PASS arm64 iOS 27.2 unsigned, {len(files)} entries, {len(rows)} catalog records')
    print(ipa.stat().st_size, hashlib.sha256(ipa.read_bytes()).hexdigest())
