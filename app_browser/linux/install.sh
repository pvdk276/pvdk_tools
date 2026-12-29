#!/usr/bin/env bash
# Build bản release và cài KP Browser cho người dùng hiện tại (không cần sudo). Chạy lại để cập nhật.
# Cần sẵn: sudo apt install libsecret-1-dev libwebkit2gtk-4.1-dev
set -euo pipefail
cd "$(dirname "$0")/.."

id=vn.pvdk.browser
data="${XDG_DATA_HOME:-$HOME/.local/share}"
app="$HOME/.local/opt/kp-browser"
icon="$data/icons/hicolor/512x512/apps/$id.png"
desktop="$data/applications/$id.desktop"

flutter build linux --release

# Chép ra chỗ tạm rồi mới đổi tên: app đang chạy không bị ghi đè giữa chừng.
mkdir -p "$(dirname "$app")" "$(dirname "$icon")" "$(dirname "$desktop")"
rm -rf "$app.new"
cp -r build/linux/x64/release/bundle "$app.new"
rm -rf "$app"
mv "$app.new" "$app"

cp assets/icon/app_icon.png "$icon"
cat > "$desktop" <<EOF
[Desktop Entry]
Type=Application
Name=KP Browser
Comment=Trình duyệt web
Exec="$app/app_browser"
Icon=$id
Terminal=false
Categories=Network;WebBrowser;
StartupWMClass=$id
EOF
update-desktop-database "$(dirname "$desktop")" 2>/dev/null || true
gtk-update-icon-cache -q "$data/icons/hicolor" 2>/dev/null || true
echo "Đã cài: $app"
