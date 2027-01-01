#!/bin/bash
# Usage: release-pack.sh arm64|x64 [FOLDER]
# Pack the app made by release-build.sh into a zip file in FOLDER, by default
# the current one.  The app gets all libraries it needs, so it starts on a Mac
# without MacPorts.  Native compilation of packages still needs MacPorts gcc
# and turns itself off without it.
set -eo pipefail
arch=$1 folder=$(cd "${2:-.}" && pwd)
. "$(dirname "$0")/release-env.sh"
if [ "$arch" = arm64 ]; then
  DIRS=("/opt/local/lib/gcc$gcc" "$deps/lib" /opt/local/lib)
else
  DIRS=("$deps/lib/gcc$gcc" "$deps/lib")
fi
APP=$app/Emacs.app
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
ZIP=$folder/Emacs-$VERSION-macos-$arch.zip
FW=$APP/Contents/Frameworks BIN=$APP/Contents/MacOS
MINOS=$(vtool -show-build "$BIN/Emacs" | awk '/minos/||(/ version /&&!v){v=$2} END{print v}')
mkdir -p "$FW"

# Print the libraries the binary $1 takes from outside of the app and macOS.
outside () {
  otool -L "$1" | awk 'NR>1 {print $1}' \
    | grep -vE '^(/usr/lib|/System|@executable_path|@loader_path)' | grep / || true
}

# Put the libraries the binary $1 needs into the app, to be found under $2.
bundle () {
  local ref name d src
  for ref in $(outside "$1"); do
    name=$(basename "$ref")
    [ "$(basename "$1")" = "$name" ] && continue
    if [ ! -e "$FW/$name" ]; then
      src=
      for d in "${DIRS[@]}"; do [ -e "$d/$name" ] && { src=$d/$name; break; }; done
      [ -n "$src" ] || { echo "No $name for $1" >&2; exit 1; }
      cp -L "$src" "$FW/$name"; chmod 644 "$FW/$name"
      install_name_tool -id "@loader_path/$name" "$FW/$name" 2>/dev/null
      bundle "$FW/$name" @loader_path
    fi
    install_name_tool -change "$ref" "$2/$name" "$1" 2>/dev/null
  done
}

TOOLS=$(find "$BIN/bin" "$BIN/libexec" -type f -perm +111 | while read -r f; do
  if file "$f" | grep -q Mach-O; then echo "$f"; fi
done)
bundle "$BIN/Emacs" @executable_path/../Frameworks
for f in $TOOLS; do
  case $f in */bin/*) p=@loader_path/../../Frameworks;; *) p=@loader_path/../../../Frameworks;; esac
  bundle "$f" "$p"
done
for f in "$BIN/Emacs" $TOOLS "$FW"/*.dylib; do
  rpaths "$f" | while read -r r; do
    install_name_tool -delete_rpath "$r" "$f" 2>/dev/null
  done
  [ -z "$(outside "$f" | grep -v "^$(basename "$f")$")" ] || { echo "Outside reference in $f"; outside "$f"; exit 1; }
done
rm -rf "$APP/Contents/Resources/lib/systemd"
# The memory image keeps the login and full name of who built it and the name
# of the Mac.  Emacs looks up the current ones when it starts, so blank them
# without changing their length.
/usr/bin/python3 - "$(id -un)" "$(id -F)" "$(hostname)" "$(hostname -s)" \
  -- "$BIN"/libexec/*/Emacs.pdmp <<'P'
import sys
split = sys.argv.index('--')
names = [n.encode() for n in sys.argv[1:split] if n]
for path in sys.argv[split + 1:]:
    data = open(path, 'rb').read()
    for name in names:
        while b'\0' + name + b'\0' in data:
            data = data.replace(b'\0' + name + b'\0', b'\0' + b'x' * len(name) + b'\0')
    open(path, 'wb').write(data)
P
cat > "$APP/Contents/Resources/site-lisp/site-start.el" <<L
;;; site-start.el --- Site settings of this Emacs build  -*- lexical-binding: t; no-byte-compile: t -*-
;; Native compilation of packages needs the GCC libraries of MacPorts gcc$gcc.
(defvar native-comp-driver-options)
(defvar native-comp-jit-compilation)
(let* ((dir "/opt/local/lib/gcc$gcc")
       (libs (ignore-errors
                (car (file-expand-wildcards (concat dir "/gcc/*/*/libgcc.a"))))))
  (if libs
      (setq native-comp-driver-options
            (list (concat "-L" dir)
                  (concat "-L" (directory-file-name (file-name-directory libs)))
                  ;; GCC derives a version from macOS 27 that clang rejects.
                  "-mmacosx-version-min=$MINOS"))
    (setq native-comp-jit-compilation nil)))
L
for f in "$FW"/*.dylib $TOOLS; do codesign --force --sign - "$f" 2>/dev/null; done
# A folder named like a bundle inside libexec stops codesign.
mv "$BIN/libexec" "$APP/Contents/_libexec"
codesign --force --deep --sign - "$APP"
mv "$APP/Contents/_libexec" "$BIN/libexec"
# A public app must not name the home folder of who builds it.
if grep -rqaF "$HOME" "$APP"; then
  echo "Names $HOME, not packed:" >&2; grep -rlaF "$HOME" "$APP" | head >&2; exit 1
fi
rm -f "$ZIP"; ditto -c -k --keepParent --sequesterRsrc "$APP" "$ZIP"
shasum -a 256 "$ZIP"
