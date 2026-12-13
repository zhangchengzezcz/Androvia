#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Build host utilities from a local erofs-utils 1.9.4 tarball, including raw xattr reporting.
set -euo pipefail
CDPATH= cd -- "$(dirname "$0")/../../.build"
archive="$PWD/erofs-utils-1.9.4.tar.gz"
expected=7d135aa2550326a5acf20f53c518aea5a8900015ce50700044e40f818c31dd80
[[ "$(shasum -a 256 "$archive" | cut -d' ' -f1)" == "$expected" ]]
out="$PWD/androvia-tools"
mkdir -p "$out"
scratch=$(mktemp -d "$PWD/erofs.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
CDPATH= cd -- "$scratch"
tar -xf "$archive" --strip-components 1
python3 - <<'PY'
from pathlib import Path
p = Path('dump/main.c')
source = p.read_text()
marker = 'fprintf(stdout, "Uid: %u'
assert source.count(marker) == 1
p.write_text(source.replace(marker, r'''
    char names[4096], value[4096], sctx[512] = {0};
    int count = erofs_listxattr(&inode, names, sizeof(names));
    if (count < 0 || count > sizeof(names)) exit(2);
    for (int ix = 0; ix < count; ix += strlen(names + ix) + 1) {
        int size = erofs_getxattr(&inode, names + ix, value, sizeof(value));
        if (size < 0 || size > sizeof(value)) exit(2);
        printf("Xattr %s ", names + ix);
        for (int j = 0; j < size; j++) printf("%02x", (unsigned char)value[j]);
        puts("");
    }
    int nctx = erofs_getxattr(&inode, "security.selinux", sctx, sizeof(sctx) - 1);
    printf("SELinux %d: %s\n", nctx, sctx);
    ''' + marker))
PY
cat >config.h <<'END'
#define PACKAGE_VERSION "1.9.4"
#define PACKAGE_NAME "erofs-utils"
#define HAVE_UNISTD_H 1
#define HAVE_PTHREAD_H 1
#define HAVE_LIBZSTD 1
#define HAVE_ZLIB 1
#define HAVE_SYS_XATTR_H 1
#define HAVE_SYS_RESOURCE_H 1
#define HAVE_SYS_IOCTL_H 1
#define HAVE_GETRLIMIT 1
#define HAVE_SYSCONF 1
#define HAVE_PWRITEV 1
#define HAVE_UTIMENSAT 1
END
flags="-I. -Iinclude -I/opt/homebrew/opt/zstd/include -DHAVE_CONFIG_H -D_DARWIN_C_SOURCE -O2"
files=$(sed -n '/^liberofs_la_SOURCES = config/,/base64.c/p' lib/Makefile.am|grep -Eo '[a-z_0-9]+\.c')
clang $flags -c $(for f in $files kite_deflate.c compressor_deflate.c compressor_libzstd.c xxhash.c gzran.c; do echo lib/$f;done)
for t in mkfs fsck dump;do clang $flags -o $t.erofs $t/main.c *.o -L/opt/homebrew/opt/zstd/lib -lzstd -lz;done
cp mkfs.erofs fsck.erofs dump.erofs "$out/"
