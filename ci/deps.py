"""Build static dependencies for iOS and Simulator from verified release archives."""
from pathlib import Path
import subprocess as sp
import re, os

source = Path('upstream/CMakeLists.txt').read_text()
# Reuse the dependency pins from this exact ElfHub revision, without its Android toolchain.
def spec(name):
    block = source.split('ExternalProject_Add(\n  '+name+'\n')[1].split('  CMAKE_ARGS')[0]
    return re.search(r'  URL (.*?)\n  URL_HASH', block,re.S)[1].split(),block.split('URL_HASH ')[1].strip()

def build(sdk):
    prefix = Path('deps',sdk).resolve()
    os.environ['PKG_CONFIG_LIBDIR'] = str(prefix/'lib/pkgconfig')
    os.environ['PKG_CONFIG_PATH'] = ''
    if (prefix/'complete').exists():
        return
    out = Path('build',sdk,'deps').resolve()
    out.mkdir(exist_ok=True,parents=True)
    cmake = """cmake_minimum_required(VERSION 3.22)
project(ElfDeps NONE)
include(ExternalProject)
"""
    def lib(name,flags='',requires='',custom=None):
        nonlocal cmake
        urls,checksum = custom or spec(name)
        cmake += f"""
ExternalProject_Add({name}
  URL {' '.join(urls)}
  URL_HASH {checksum}
  DOWNLOAD_EXTRACT_TIMESTAMP TRUE
  {'DEPENDS '+requires if requires else ''}
  CMAKE_ARGS -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT={sdk} -DCMAKE_OSX_ARCHITECTURES=arm64
    -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5
    -DCMAKE_INSTALL_PREFIX={prefix} -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_PREFIX_PATH={prefix}
    -DCMAKE_FIND_ROOT_PATH={prefix} -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
    -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY
    -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF {flags}
  BUILD_COMMAND cmake --build <BINARY_DIR> --parallel 3
  INSTALL_COMMAND cmake --install <BINARY_DIR>)
"""
    lib('libogg','-DINSTALL_DOCS=OFF')
    lib('libvorbis', f'-DOGG_INCLUDE_DIR={prefix}/include -DOGG_LIBRARY={prefix}/lib/libogg.a','libogg')
    lib('freetype','-DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_BZIP2=ON')
    lib('xz','-DXZ_TOOL_XZ=OFF -DXZ_TOOL_XZDEC=OFF -DXZ_TOOL_LZMADEC=OFF -DXZ_TOOL_LZMAINFO=OFF -DXZ_TOOL_SCRIPTS=OFF -DXZ_DOC=OFF -DXZ_NLS=OFF')
    off = 'TAR CPIO CAT UNZIP TEST OPENSSL NETTLE MBEDTLS LIBB2 LZ4 LZO ZSTD BZip2 LIBXML2 EXPAT PCREPOSIX PCRE2 ACL XATTR'.split()
    lib('libarchive',' '.join('-DENABLE_'+f+'=OFF' for f in off)+f' -DENABLE_LZMA=ON -DLIBLZMA_INCLUDE_DIR={prefix}/include -DLIBLZMA_LIBRARY={prefix}/lib/liblzma.a -DENABLE_ZLIB=ON','xz')
    lib('SDL2','-DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF -DSDL_TESTS=OFF -DSDL_DUMMYVIDEO=ON -DSDL_RENDER_METAL=OFF -DSDL_HIDAPI=OFF',
        custom=(['https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz'],'SHA256=5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165'))
    (out/'CMakeLists.txt').write_text(cmake)
    sp.run(['cmake','-G','Ninja','-S',out,'-B',out/'b'],check=True)
    sp.run(['cmake','--build',out/'b','--parallel','2'],check=True)
    for name in ('ogg','vorbis','vorbisfile','freetype','archive','lzma','SDL2'):
        assert (prefix/'lib'/f'lib{name}.a').is_file(), name
    assert '#define SDL_VIDEO_DRIVER_DUMMY 1' in (prefix/'include/SDL2/SDL_config.h').read_text()
    (prefix/'complete').touch()

for platform in ('iphoneos','iphonesimulator'):
    build(platform)
