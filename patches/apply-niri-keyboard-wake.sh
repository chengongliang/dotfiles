#!/usr/bin/env bash
# 在已解压的 Niri 26.04 源码目录运行。删除下方 drop-in 并 daemon-reload 即可恢复系统版。
set -euo pipefail
patch_file=$(realpath "$(dirname "$0")/niri-keyboard-wake-when-locked.patch")
if ! patch -p1 -R --dry-run -f < "$patch_file" >/dev/null; then
    patch -p1 --forward < "$patch_file"
fi
CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_DEBUG=0 cargo build --release --locked -j 5
target/release/niri validate
[[ $(target/release/niri --version) == 'niri 26.04'* ]]
[[ $(/usr/bin/niri --version) == 'niri 26.04'* ]]
bin=$HOME/.local/bin/niri-keyboard-wake
unit=$HOME/.config/systemd/user/niri.service.d/keyboard-wake.conf
install -Dm755 target/release/niri "$bin"
mkdir -p "$(dirname "$unit")"
cat > "$unit" <<'EOF'
[Service]
ExecStart=
ExecStart=/bin/bash -c 'if [[ $(/usr/bin/niri --version) == "niri 26.04"* ]] && "%h/.local/bin/niri-keyboard-wake" validate; then exec "%h/.local/bin/niri-keyboard-wake" --session; fi; exec /usr/bin/niri --session'
EOF
systemctl --user daemon-reload
