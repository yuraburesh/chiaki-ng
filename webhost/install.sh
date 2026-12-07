#!/bin/bash
# AnyPlay 165: встановити або оновити хост гри в браузері на проміжному сервері (Debian 12).
# Запуск: curl -fsSL https://raw.githubusercontent.com/yuraburesh/chiaki-ng/anyplay/webhost/install.sh | sudo bash
# Бере найновіший реліз anyplay-webhost-rN, ставить у /opt/anyplay і запускає службу anyplay-webhost.
set -euo pipefail
REPO=yuraburesh/chiaki-ng
PS5=${ANYPLAY_PS5:-10.67.0.2}   # домашній роутер у WireGuard: він передає порти Remote Play на приставку
apt-get install -y -q libqt6core6 libqt6network6 libopus0 libjson-c5 libminiupnpc17 libevent-2.1-7 >/dev/null
TAG=$(curl -fsSL "https://api.github.com/repos/$REPO/releases?per_page=30" | python3 -c 'import json,sys; print(next(r["tag_name"] for r in json.load(sys.stdin) if r["tag_name"].startswith("anyplay-webhost-")))')
echo "реліз: $TAG"
mkdir -p /opt/anyplay
curl -fsSL -o /opt/anyplay/anyplay-webhost.new "https://github.com/$REPO/releases/download/$TAG/anyplay-webhost"
chmod 755 /opt/anyplay/anyplay-webhost.new
mv -f /opt/anyplay/anyplay-webhost.new /opt/anyplay/anyplay-webhost
echo "$TAG" > /opt/anyplay/webhost-version
cat > /etc/systemd/system/anyplay-webhost.service <<UNIT
[Unit]
Description=AnyPlay: гра в браузері (хост)
After=network-online.target wg-quick@wg0.service
Wants=network-online.target

[Service]
ExecStart=/opt/anyplay/anyplay-webhost --key relay --ps5 $PS5
Restart=always
RestartSec=5
DynamicUser=yes
MemoryMax=450M
Nice=-5

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable anyplay-webhost >/dev/null 2>&1
systemctl restart anyplay-webhost
sleep 3
systemctl --no-pager --lines=8 status anyplay-webhost | tail -8
