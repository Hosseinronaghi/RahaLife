"""Repair the release payload on a Windows x64 Visual Studio runner."""
import ctypes as ct
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import tempfile

pin = 'da607da739fa6047df13e66a2af6b8bec7c2a498'
root = Path(sys.argv[1]).resolve(strict=True)
src = Path(sys.argv[2]).resolve(strict=True)
assert sp.check_output(['git', '-C', src, 'rev-parse', 'HEAD'], text=True).strip() == pin
names = Path(__file__).with_name('exports.txt').read_text().split()
assert len(set(names)) == 86
with tempfile.TemporaryDirectory() as tmp:
    # Retain Chromium-style aliases for callers of the original DLL.
    aliases = '\n'.join(f'{name}={name[5:]}' for name in names)
    (Path(tmp)/'compat.def').write_text('EXPORTS\n'+aliases+'\n')
    (Path(tmp)/'CMakeLists.txt').write_text(
        'cmake_minimum_required(VERSION 3.18)\nproject(compat C)\n'
        f'add_subdirectory("{src.as_posix()}" upstream)\n'
        'target_sources(zlib PRIVATE compat.def)\n'
        'set_target_properties(zlib PROPERTIES OUTPUT_NAME zlib)\n')
    sp.check_call(['cmake','-S',tmp,'-B',tmp+'/build','-A','x64','-DZLIB_BUILD_TESTING=OFF'])
    sp.check_call(['cmake','--build',tmp+'/build','--config','Release','--target','zlib'])
    shutil.copy(next(Path(tmp).rglob('zlib.dll')),root)
shutil.copy(src/'LICENSE',root/'zlib-LICENSE.txt')
vs = Path('C:/Program Files/Microsoft Visual Studio/2022/Enterprise/VC')
crt = max((vs/'Redist/MSVC').glob('*/x64/Microsoft.VC143.CRT'),
          key=lambda d: tuple(map(int,d.parents[1].name.split('.'))))
for dll in crt.glob('*.dll'):
    shutil.copy(dll,root)
dump = max((vs/'Tools/MSVC').glob('*/bin/Hostx64/x64/dumpbin.exe'))
for binary in [*root.rglob('*.dll'),root/'raha_life.exe',root/'data/app.so']:
    info = sp.check_output([dump,'/dependents',binary], text=True, errors='replace')
    if re.search(r'(?i)(ucrtbased|(?:msvcp|vcruntime|concrt|msvcr)\d+(?:_\d+)?d)\.dll',info):
        raise RuntimeError(info)
for required in ['vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll','sqlite3mc.dll',
                 'data/flutter_assets/assets/fonts/Vazirmatn.ttf']:
    assert (root/required).stat().st_size
lib = ct.CDLL(str(root/'zlib.dll'))
for name in names:
    getattr(lib,name)
lib.zlibVersion.restype = ct.c_char_p
assert lib.zlibVersion() == b'1.3.2'
data = bytes(range(256))*400
encoded = ct.create_string_buffer(lib.compressBound(len(data)))
decoded = ct.create_string_buffer(len(data))
n,m = ct.c_ulong(len(encoded)),ct.c_ulong(len(data))
assert lib.Cr_z_compress2(encoded,ct.byref(n),data,len(data),6)==0
assert lib.uncompress(decoded,ct.byref(m),encoded,n)==0 and decoded.raw==data
assert ct.CDLL(str(root/'raha_core.dll')).raha_eval(0,0,0,0,0)==110
print('Release CRT scan, Rust, 86 aliases and native zlib round trip passed')
