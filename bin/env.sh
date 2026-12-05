# Sourced by the scripts in bin/: where the Geng compiler is.
#
# Geng has not had its first release, so the compiler is a geng-lang
# checkout's, built there with `devbox run build`. GENG_LANG names the
# checkout (~/prj/geng-lang by default). After the release this becomes
# the installed `geng`.
GENG_LANG="${GENG_LANG:-$HOME/prj/geng-lang}"
compiler="$GENG_LANG/vendor/gren-lang/compiler"
geng_node="$GENG_LANG/.devbox/nix/profile/default/bin/node"
for need in "$compiler/app" "$compiler/geng" "$geng_node"; do
  [ -e "$need" ] || { echo "no $need: build the compiler in $GENG_LANG (devbox run build)" >&2; exit 1; }
done
export GENG_LANG
export GENG_BIN="$compiler/geng"
export GENG_CORE="$GENG_LANG/vendor/gren-lang/core"
export GENG_DEP_ERRORS=1
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GENG_HOME="$root/.geng/home"
geng() { "$geng_node" "$compiler/app" "$@"; }
