# Sourced by the scripts in bin/: where the Geng compiler is.
#
# The installed `geng` on PATH (Geng 0.1.0 or later), on the node on PATH,
# unless a geng-lang checkout is there to use instead: the one GENG_LANG
# names, or ../geng-lang beside this repository when its compiler is
# built, run on its devbox's node. A checkout's compiler is built there
# with `devbox run build`.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -z "${GENG_LANG:-}" ] && [ -x "$root/../geng-lang/compiler/app" ]; then
  GENG_LANG="$(cd "$root/../geng-lang" && pwd)"
fi
if [ -n "${GENG_LANG:-}" ]; then
  compiler="$GENG_LANG/compiler"
  geng_node="$GENG_LANG/.devbox/nix/profile/default/bin/node"
  for need in "$compiler/app" "$geng_node"; do
    [ -e "$need" ] || { echo "no $need: build the compiler in $GENG_LANG (devbox run build)" >&2; exit 1; }
  done
  export GENG_LANG
  # the backend, which only a checkout from before the compiler was one
  # native program has, and only its app reads
  export GENG_BIN="$compiler/geng"
  export GENG_STD="$GENG_LANG/std"
  # node is on PATH for a checkout whose app is a node program
  geng() { PATH="$(dirname "$geng_node"):$PATH" "$compiler/app" "$@"; }
else
  command -v geng >/dev/null || {
    echo "no geng: install Geng 0.1.0 or later (https://geng-lang.org) and put its bin/ on PATH, or set GENG_LANG to a geng-lang checkout" >&2
    exit 1
  }
  geng_node="$(command -v node)" || { echo "no node: Geng runs on Node.js 22 or later" >&2; exit 1; }
fi
export GENG_HOME="$root/.geng/home"
