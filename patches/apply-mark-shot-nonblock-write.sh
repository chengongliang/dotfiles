#!/usr/bin/env bash
# 修复 mark-shot 复制图片到剪贴板时被截断：粘贴出来的图是坏的，noctalia 剪贴板面板
# （Mod+V）里只显示占位图标。
#
# 病因：Wayland 客户端（如 noctalia 的 clipboard_service.cpp）用 pipe2(O_NONBLOCK) 建
# 剪贴板数据管道，fd 经 SCM_RIGHTS 传给数据源时 O_NONBLOCK 保留。mark-shot 的
# ImageSource::send 直接 write_all，pipe 写满时 write 返回 EAGAIN，而 write_all 对
# WouldBlock 不重试、立刻报错退出，只把前面一部分 PNG 写进管道。日志表现：
#   【图片剪贴板】【发送结束】Resource temporarily unavailable (os error 11)
# 接收方把半张 PNG 当完整图入库，预览解码时报 deflate: truncated input。
#
# 补丁在发送前清掉 O_NONBLOCK。发送本就在独立线程里做，阻塞写不会卡界面。
#
# mark-shot 升级会覆盖 /usr/lib/mark-shot/mark-shot，升级后重新执行本脚本即可恢复。
# 首次执行需要下载并编译全部依赖（约 15-20 分钟），之后增量编译约 1 分钟。
#
# 用法：
#   ./apply-mark-shot-nonblock-write.sh            # 打补丁 + 编译 + 安装
#   ./apply-mark-shot-nonblock-write.sh --check    # 只报告当前状态，不改任何文件
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
PATCH_FILE="$SCRIPT_DIR/mark-shot-nonblock-write.patch"
SRC_DIR="${SRC_DIR:-$HOME/.cache/mark-shot-src}"
INSTALL_DIR="/usr/lib/mark-shot"
TARGET="$INSTALL_DIR/mark-shot"
SENTINEL="$INSTALL_DIR/.local-patch-nonblock-write"
CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

[[ -f "$PATCH_FILE" ]] || { echo "找不到补丁：$PATCH_FILE" >&2; exit 1; }
[[ -x "$TARGET" ]] || { echo "找不到已安装的 mark-shot：$TARGET" >&2; exit 1; }

# 预编译包记录了它对应的 commit，按同一个 commit 打补丁，避免落在未发布的 main 上
PKG_COMMIT="$(cat "$INSTALL_DIR/SOURCE-COMMIT" 2>/dev/null || echo unknown)"
PATCH_SUM="$(sha256sum "$PATCH_FILE" | cut -d' ' -f1)"
WANT="commit=$PKG_COMMIT patch=$PATCH_SUM"

if [[ -f "$SENTINEL" ]] && [[ "$(cat "$SENTINEL")" == "$WANT" ]] \
   && [[ "$SENTINEL" -nt "$TARGET" ]]; then
    echo "已打过补丁，无需重做：$(mark-shot --version 2>/dev/null || echo "$TARGET")"
    exit 0
fi

echo "当前包对应 commit：$PKG_COMMIT"
echo "补丁 sha256：${PATCH_SUM:0:12}…"

if [[ "$CHECK_ONLY" == 1 ]]; then
    echo "未打补丁（或二进制已被升级覆盖）。去掉 --check 执行安装。"
    exit 0
fi

command -v cargo >/dev/null || { echo "缺少 cargo，请先安装 rust" >&2; exit 1; }

if [[ ! -d "$SRC_DIR/.git" ]]; then
    echo "克隆 mark-shot 源码到 $SRC_DIR …"
    git clone https://github.com/jswysnemc/mark-shot "$SRC_DIR"
fi

cd "$SRC_DIR"
# 工作区可能残留上次的改动，先回到干净状态再对到包对应的 commit
git checkout -- . 2>/dev/null || true
if [[ "$PKG_COMMIT" != "unknown" ]] && git cat-file -e "$PKG_COMMIT^{commit}" 2>/dev/null; then
    git reset --hard "$PKG_COMMIT"
else
    echo "警告：取不到 commit $PKG_COMMIT，使用当前 HEAD（$(git rev-parse --short HEAD)）" >&2
fi

if git apply --reverse --check "$PATCH_FILE" 2>/dev/null; then
    echo "补丁已应用。"
else
    git apply "$PATCH_FILE"
    echo "补丁已应用。"
fi

echo "开始编译（首次约 15-20 分钟）…"
cargo build --release --locked

sudo cp -a "$TARGET" "$TARGET.pkg.bak"
sudo install -m 755 "$SRC_DIR/target/release/mark-shot" "$TARGET"
printf '%s\n' "$WANT" | sudo tee "$SENTINEL" >/dev/null

echo "已安装：$(mark-shot --version)"
echo "原有二进制备份：$TARGET.pkg.bak"
echo "验证：复制一张大图后查看 $HOME/.local/state/mark-shot/mark-shot.log，"
echo "     不应再出现「发送结束 Resource temporarily unavailable」。"
