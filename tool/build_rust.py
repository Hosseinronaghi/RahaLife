"""Build a native kernel with no third-party crates, after flutter create."""
import os, shutil, subprocess, sys
from pathlib import Path
def run(*args):
    subprocess.run(list(map(str,args)),check=True)
target=sys.argv[1]
out=Path('build/raha_core').resolve()
out.mkdir(parents=True,exist_ok=True)
def build(triple, dest, *extra, static=False):
    run('rustup','target','add',triple)
    dest.parent.mkdir(parents=True,exist_ok=True)
    run('rustc','--edition=2021','--crate-type', 'staticlib' if static else 'cdylib',
        '--target',triple,'-C','panic=abort','-O','native/src/lib.rs','-o',dest,*extra)
if target.startswith('android'):
    root=Path(os.environ['ANDROID_HOME'])/'ndk'
    ndk=sorted(root.glob('*/toolchains/llvm/prebuilt/*/bin'),key=lambda p:tuple(int(x) for x in p.parents[4].name.split('.') if x.isdigit()))[-1]
    arch='x86_64' if target.endswith('x64') else 'aarch64'
    abi='x86_64' if arch=='x86_64' else 'arm64-v8a'
    triple=arch+'-linux-android'
    build(triple,Path('android/app/src/main/jniLibs')/abi/'libraha_core.so',
          '-C',f'linker={ndk}/{triple}24-clang','-C','link-arg=-Wl,-z,max-page-size=16384')
elif target in ('macos','ios'):
    mac=target=='macos'
    parts=[]
    for arch in (['aarch64','x86_64'] if mac else ['aarch64']):
        triple=arch+'-apple-'+('darwin' if mac else 'ios')
        dest=out/(triple+'.a')
        build(triple,dest,static=True)
        parts.append(dest)
    archive=out/'libraha_core.a'
    if mac: run('lipo','-create',*parts,'-output',archive)
    else: shutil.copyfile(parts[0],archive)
    config=Path('macos/Runner/Configs/Release.xcconfig' if mac else 'ios/Flutter/Release.xcconfig')
    line='OTHER_LDFLAGS = $(inherited) -Wl,-u,_raha_eval -Wl,-export_dynamic "$(SRCROOT)/../build/raha_core/libraha_core.a"'
    if not mac:
        # Archive installs strip the main executable by default. Keep public
        # exports discoverable by Dart FFI even without a Swift call site.
        line += '\nSTRIP_STYLE = non-global\nSTRIP_INSTALLED_PRODUCT = NO\nCOPY_PHASE_STRIP = NO'
    if line not in config.read_text():
        with config.open('a') as f: f.write('\n'+line+'\n')
elif target in ('windows','linux'):
    run('cargo','build','--manifest-path','native/Cargo.toml','--release','--locked','--offline')
    windows=target=='windows'
    name='raha_core.dll' if windows else 'libraha_core.so'
    folder=Path('build/windows/x64/runner/Release' if windows else 'build/linux/x64/release/bundle/lib')
    if not folder.is_dir(): raise RuntimeError('Missing Flutter bundle')
    shutil.copyfile(Path('native/target/release')/name,folder/name)
    import ctypes
    evaluate=ctypes.CDLL(str((folder/name).resolve())).raha_eval
    if evaluate(0,0,0,0,0)!=110 or evaluate(1,31,28,0,0)!=28:
        raise RuntimeError("Failed packaged Rust probe")
else: raise ValueError(target)
