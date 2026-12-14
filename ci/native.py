"""Select the exact native source lists in upstream, patch a temporary build copy only."""
from pathlib import Path as P
import shutil, subprocess, sys, re, concurrent.futures
sdk = sys.argv[1]
sim = sdk == 'iphonesimulator'
assert sim or sdk == 'iphoneos'
dst = P('build')/sdk
stage = P('deps')/sdk
ai5 = dst/'ai5_engine'
shutil.copytree('upstream/ai5_engine',ai5,dirs_exist_ok=True)
src = ai5/'ai5-sdl2'
lib = src/'subprojects/libai5'
ai6 = P('upstream/engine')
(src/'version.h').write_text('#define AI5_SDL2_VERSION "ElfHub-iOS"\n')
paths = dict(NULIB_DIR=lib/'nulib',LIBAI5_DIR=lib,AI5_SRC_DIR=src,COMPAT_DIR=ai5/'compat')
files = [paths[k]/name for k,name in re.findall(r'"\$\{(\w+_DIR)\}/([^"]+\.c)"',(ai5/'CMakeLists.txt').read_text())]
files += [ai6/f for f in re.findall(r'ai6_\w+\.c',(ai6/'CMakeLists.txt').read_text().split('if(ANDROID)')[0])]
assert len(files) > 90 and all(f.is_file() for f in files)
for f in (src/'src').rglob('*.c'):
    s = f.read_text()
    # The upstream mobile paths include restart, setjmp + cleanup, touch and single-window menus.
    # Do not define __ANDROID__ globally (would select JNI and Android system headers).
    s = s.replace('__ANDROID__','ELF_MOBILE')
    # iOS SDL 2.32 drops RenderCopy calls to hidden windows even with software
    # rendering. The dummy video driver owns no UIWindow, so keep its surface shown.
    s = s.replace('SDL_WINDOW_RESIZABLE | SDL_WINDOW_FULLSCREEN_DESKTOP','SDL_WINDOW_SHOWN')
    if f.name == 'gfx.c' and f.parent == src/'src':
        assert 'Uint32 win_flags = SDL_WINDOW_SHOWN;' in s
    s = s.replace('SDLMAIN_DECLSPEC int main(', 'int elf_ai5_main(').replace('optind = 1;', 'optreset = 1; optind = 1;')
    s = s.replace('SDL_RenderPresent(gfx.renderer)', 'elf_present(gfx.renderer)')
    s = s.replace('SDL_PollEvent(', 'elf_poll(').replace('SDL_WaitEventTimeout(', 'elf_wait(')
    if f.name == 'main.c':
        assert 'int elf_ai5_main(' in s
        # Never override the chosen bundled font with a PC-specific AI5SDL2.INI path.
        s = s.replace('free(config->font_path);', 'if (config->font_path) return 1;\n\t\tfree(config->font_path);')
    f.write_text(s)
includes = [P('Native'),stage/'include',stage/'include/SDL2',stage/'include/freetype2',
            ai5/'compat',src,src/'include',lib/'include',lib/'nulib/include',ai6]
flags = ['xcrun','--sdk',sdk,'clang','-target','arm64-apple-ios16.0'+('-simulator' if sim else ''),
         '-isysroot',subprocess.check_output(['xcrun','--sdk',sdk,'--show-sdk-path'],text=True).strip(),
         '-std=gnu11','-O2','-DNDEBUG','-DELF_MOBILE','-DEMBED_TAHOMA','-DAI5_DATA_DIR="."','-DSDL_MAIN_HANDLED',
         '-Wno-deprecated-declarations','-Wno-format','-Wno-nullability-completeness',
         *['-I'+str(x) for x in includes]]
def compile_c(f):
    obj = dst/('_'.join(f.parts)+'.o')
    extra = ['-include','Native/hook.h'] if src/'src' in f.parents else []
    subprocess.run([*flags,*extra,'-c',f,'-o',obj],check=True)
    return obj
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
    objects = list(pool.map(compile_c, files+sorted(P('Native').glob('*.c'))))
subprocess.run(['xcrun','libtool','-static','-o',dst/'libElf.a',*objects],check=True)
print(f"{sdk}: {len(objects)} native objects")
