# Settings shared by the release scripts, for the architecture in $arch.
case $arch in
  arm64) gcc=14 ;;
  x64) gcc=12 ;;
  *) echo "Which architecture, arm64 or x64?" >&2; exit 1 ;;
esac
# Emacs names the folders it is built in, so they tell nothing personal.
# The real path of /tmp: through the link, Emacs misses its .eln files.
top=/private/tmp/emacs-mac
src=$top/$arch app=$top/app-$arch deps=$top/deps-$arch

# Print the run paths of the binary $1.
rpaths () {
  otool -l "$1" | awk '/LC_RPATH/ {r=1} r && / path / {print $2; r=0}'
}
