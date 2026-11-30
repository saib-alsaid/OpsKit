#!/usr/bin/env bash
# OpsKit kurulum betiği: `ops` komutunu PATH'e ekler (symlink).
# Kullanım:  sudo ./install.sh          -> /usr/local/bin/ops
#            PREFIX=$HOME/.local ./install.sh
#            sudo ./install.sh --uninstall
set -e
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${PREFIX:-/usr/local}"
TARGET="$PREFIX/bin/ops"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -f "$TARGET" && echo "OpsKit kaldırıldı: $TARGET"
  exit 0
fi

mkdir -p "$PREFIX/bin" 2>/dev/null || { echo "Yetki yok. 'sudo ./install.sh' deneyin veya PREFIX=\$HOME/.local ./install.sh"; exit 1; }
chmod +x "$ROOT/ops" "$ROOT"/modules/*.sh 2>/dev/null || true
ln -sf "$ROOT/ops" "$TARGET"
echo "Kurulum tamam: $TARGET -> $ROOT/ops"
echo "Deneyin: ops help"
