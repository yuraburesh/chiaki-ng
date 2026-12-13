#!/bin/bash
# AnyPlay 166: встановити або оновити хост гри в браузері на проміжному сервері (Debian 12).
# Запуск: curl -fsSL https://raw.githubusercontent.com/yuraburesh/chiaki-ng/anyplay/webhost/install.sh | sudo bash
# Бере найновіший реліз anyplay-webhost-rN (за номером N: GitHub віддає релізи не за часом), ставить у /opt/anyplay і запускає службу anyplay-webhost.
set -euo pipefail
REPO=yuraburesh/chiaki-ng
PS5=${ANYPLAY_PS5:-10.67.0.2}   # домашній роутер у WireGuard: він передає порти Remote Play на приставку
apt-get install -y -q libqt6core6 libqt6network6 libopus0 libjson-c5 libminiupnpc17 libevent-2.1-7 >/dev/null
TAG=$(curl -fsSL "https://api.github.com/repos/$REPO/releases?per_page=30" | python3 -c 'import json,sys,re; t=[r["tag_name"] for r in json.load(sys.stdin) if not r.get("draft") and re.fullmatch(r"anyplay-webhost-r\d+", r["tag_name"])]; print(max(t, key=lambda x: int(x.rsplit("r", 1)[1])) if t else "")')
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
# Самооновлення (власник дозволив 07.12.2026): раз на 10 хв перевіряємо, чи є новіший реліз anyplay-webhost-rN;
# якщо є — ставимо його цим самим скриптом. Хост перезапускається лише коли немає гри (див. webhost-update.sh).
cat > /opt/anyplay/webhost-update.sh <<'UPD'
#!/bin/bash
set -euo pipefail
REPO=yuraburesh/chiaki-ng
NEW=$(curl -fsSL "https://api.github.com/repos/$REPO/releases?per_page=30" | python3 -c 'import json,sys,re; t=[r["tag_name"] for r in json.load(sys.stdin) if not r.get("draft") and re.fullmatch(r"anyplay-webhost-r\d+", r["tag_name"])]; print(max(t, key=lambda x: int(x.rsplit("r", 1)[1])) if t else "")')
OLD=$(cat /opt/anyplay/webhost-version 2>/dev/null || true)
[ -n "$NEW" ] && [ "$NEW" != "$OLD" ] || exit 0
# не обриваємо гру: якщо хост зараз у сесії з PS5, чекаємо наступної перевірки
LAST=$(journalctl -u anyplay-webhost -n 400 -o cat 2>/dev/null | grep -E "завдання [0-9]+:|готовий до нового завдання" | tail -1 || true)
case "$LAST" in *"готовий до нового завдання"*|"") ;; *) exit 0 ;; esac
curl -fsSL "https://raw.githubusercontent.com/$REPO/anyplay/webhost/install.sh" | bash
UPD
chmod 755 /opt/anyplay/webhost-update.sh
cat > /etc/systemd/system/anyplay-webhost-update.service <<'UNIT'
[Unit]
Description=AnyPlay: оновлення хоста гри в браузері
After=network-online.target
[Service]
Type=oneshot
ExecStart=/opt/anyplay/webhost-update.sh
UNIT
cat > /etc/systemd/system/anyplay-webhost-update.timer <<'UNIT'
[Unit]
Description=AnyPlay: перевірка оновлень хоста раз на 10 хвилин
[Timer]
OnBootSec=3min
OnUnitActiveSec=10min
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now anyplay-webhost-update.timer >/dev/null 2>&1 || true
systemctl enable anyplay-webhost >/dev/null 2>&1
systemctl restart anyplay-webhost
sleep 3
systemctl --no-pager --lines=8 status anyplay-webhost | tail -8
