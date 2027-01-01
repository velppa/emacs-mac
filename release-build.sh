#!/bin/bash
# Usage: release-build.sh arm64|x64 [COMMIT]
# Build COMMIT, by default the last one, for a public release: for any Mac
# with Apple Silicon or Intel, without personal data of who builds it.
# Changes that are not committed stay out.
#
# Both architectures build on Apple Silicon and can build at the same time.
# They need autoconf, MacPorts in /opt/local, and:
# - arm64: gcc14 of MacPorts, and tree-sitter in TREE_SITTER_PREFIX;
# - x64: libraries and gcc12 for macOS 10.13 in X64_SYSROOT.
set -eo pipefail
arch=$1 commit=${2:-HEAD}
repo=$(cd "$(dirname "$0")" && pwd -P)
. "$repo/release-env.sh"

rm -rf "$src" "$app" "$deps"
mkdir -p "$src" "$app" "$deps/bin" "$top/home"
git -C "$repo" archive "$commit" | tar x -C "$src"

# Emacs names the libraries it was built with, so they move as well.
if [ "$arch" = arm64 ]; then
  from=${TREE_SITTER_PREFIX:-$HOME/.local}
  mkdir -p "$deps/lib" "$deps/include"
  cp -R "$from"/lib/libtree-sitter* "$from/lib/pkgconfig" "$deps/lib/"
  cp -R "$from/include/tree_sitter" "$deps/include/"
else
  from=${X64_SYSROOT:-$HOME/.local/x64-sysroot}
  cp -R "$from/" "$deps/"
fi
{ grep -rlI "$from" "$deps" || true; } | while read -r f; do
  sed -i '' "s#$from#$deps#g" "$f"
done
find "$deps" -name '*.dylib' -type f | while read -r f; do
  id=$(otool -D "$f" | sed 1d)
  case $id in
    "$from"*) install_name_tool -id "$deps${id#"$from"}" "$f" 2>/dev/null ;;
  esac
  rpaths "$f" | { grep "^$from" || true; } | while read -r r; do
    install_name_tool -rpath "$r" "$deps${r#"$from"}" "$f" 2>/dev/null
  done
  codesign --force --sign - "$f" 2>/dev/null
done
ln -sf /opt/local/bin/makeinfo /opt/local/bin/pkg-config "$deps/bin/"

cd "$src"
./autogen.sh autoconf

# Emacs asks git for the commit it is built from.
git init -q
git -C "$repo" rev-parse "$commit^{commit}" > .git/HEAD
branch=$(git -C "$repo" rev-parse --abbrev-ref "$commit")
if [ -n "$branch" ] && [ "$branch" != HEAD ]; then
  mkdir -p "$(dirname ".git/refs/heads/$branch")"
  cp .git/HEAD ".git/refs/heads/$branch"
  echo "ref: refs/heads/$branch" > .git/HEAD
fi

# Emacs also keeps the environment it was built in.
bare=(env -i HOME="$top/home" TMPDIR=/private/tmp LANG=en_US.UTF-8)
options=(--with-tree-sitter --without-rsvg --without-webp --without-lcms2
         --enable-mac-app="$app" --enable-mac-self-contained)
defines='-DFD_SETSIZE=10000 -D_DARWIN_UNLIMITED_SELECT'
if [ "$arch" = arm64 ]; then
  gcclib=/opt/local/lib/gcc$gcc
  bare+=(PATH="$deps/bin:/opt/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
         MACOSX_DEPLOYMENT_TARGET=27.0)
  options+=(--with-native-compilation=aot
            "CFLAGS=-O2 -mcpu=apple-m1 $defines"
            "LDFLAGS=-L$gcclib -Wl,-rpath,$gcclib -L$deps/lib -Wl,-rpath,$deps/lib -Wl,-headerpad_max_install_names"
            "PKG_CONFIG_PATH=$deps/lib/pkgconfig:")
else
  target=x86_64-apple-darwin17/12.3.0
  gcclib=$deps/lib/gcc$gcc
  sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX13.3.sdk
  # The GCC of the sysroot looks for its tools there.
  [ -e /tmp/x64b ] || ln -sfn "$deps/tools" /tmp/x64b
  bare+=(PATH="$deps/bin:/usr/bin:/bin:/usr/sbin:/sbin"
         MACOSX_DEPLOYMENT_TARGET=10.13 SDKROOT="$sdk"
         COMPILER_PATH="$deps/libexec/gcc/$target:$gcclib/gcc/$target"
         LIBRARY_PATH="$gcclib/gcc/$target:$gcclib:$deps/lib/libgcc"
         PKG_CONFIG_LIBDIR="$deps/lib/pkgconfig")
  options+=(--build=x86_64-apple-darwin17.7.0 --with-native-compilation
            --without-dbus --with-xml2
            # The SDK has them, macOS 10.13 does not.
            ac_cv_func_aligned_alloc=no
            ac_cv_func_posix_spawn_file_actions_addchdir_np=no
            "LIBXML2_CFLAGS=-I$sdk/usr/include/libxml2" LIBXML2_LIBS=-lxml2
            'CC=clang -arch x86_64' 'OBJC=clang -arch x86_64'
            "CPPFLAGS=-I$deps/include -I$deps/include/gcc$gcc"
            "CFLAGS=-O2 -march=penryn $defines"
            "LDFLAGS=-L$gcclib -L$deps/lib -Wl,-rpath,$gcclib -Wl,-rpath,$deps/lib -Wl,-headerpad_max_install_names")
fi
"${bare[@]}" ./configure "${options[@]}"
"${bare[@]}" nice make -j5
"${bare[@]}" nice make install
echo "Built $app, next: release-pack.sh $arch"
