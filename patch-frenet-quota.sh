#!/bin/bash
set -e

if [ "$(id -u)" -ne 0 ]; then
    echo "Script ini harus dijalankan sebagai root!"
    exit 1
fi

echo "=========================================================="
echo " PATCH SANGGAR FRENET - XRAY QUOTA AUTO-LOCK"
echo "=========================================================="

# 1. Direktori kuota
mkdir -p /etc/frenet/quota /etc/frenet/lock /etc/frenet/xray

# 2. Skrip set-xray-quota
cat << 'EOF' > /usr/local/sbin/set-xray-quota
#!/bin/bash
C='\033[36m'; G='\033[32m'; R='\033[31m'; Y='\033[33m'; D='\033[90m'; N='\033[0m'; B='\033[1m'
QUOTA_DIR="/etc/frenet/quota"
DB_DIR="/etc/frenet/xray"
mkdir -p "$QUOTA_DIR"

if [ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ]; then
    PROTO="${1,,}"
    USER="$2"
    LIMIT_GB="$3"
else
    echo -e "\n ${B}${C}SET KUOTA XRAY (VMESS / VLESS / TROJAN)${N}"
    echo -e " ${D}------------------------------------------${N}"
    for f in "$DB_DIR"/*.db; do
        [ -e "$f" ] || continue
        awk -F'|' '{printf " - %-14s [%s] Exp: %s\n", $2, $1, $4}' "$f"
    done
    echo -e " ${D}------------------------------------------${N}"
    read -p " Protokol (vmess/vless/trojan): " PROTO
    PROTO="${PROTO,,}"
    read -p " Username                      : " USER
    read -p " Batas Kuota (GB, 0=unlimited) : " LIMIT_GB
fi

if [[ ! "$PROTO" =~ ^(vmess|vless|trojan)$ ]]; then
    echo -e " ${R}[!] Protokol harus vmess, vless, atau trojan.${N}"
    exit 1
fi

if [ ! -f "${DB_DIR}/${PROTO}-${USER}.db" ]; then
    echo -e " ${R}[!] Akun ${PROTO}-${USER} tidak ditemukan di ${DB_DIR}.${N}"
    exit 1
fi

if ! [[ "$LIMIT_GB" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    echo -e " ${R}[!] Format kuota tidak valid (contoh: 10 atau 50 atau 0).${N}"
    exit 1
fi

if [ "$LIMIT_GB" = "0" ]; then
    rm -f "${QUOTA_DIR}/${PROTO}-${USER}.quota"
    echo -e " ${G}[OK] Kuota ${PROTO}/${USER} diset UNLIMITED.${N}"
    exit 0
fi

BYTES=$(awk -v g="$LIMIT_GB" 'BEGIN { printf "%.0f", g * 1073741824 }')
echo "$BYTES" > "${QUOTA_DIR}/${PROTO}-${USER}.quota"
echo -e " ${G}[OK] Kuota ${Y}${PROTO}/${USER}${G} diset ke ${C}${LIMIT_GB} GB${G} (${BYTES} bytes).${N}"
EOF

# 3. Skrip limit-xray-quota
cat << 'EOF' > /usr/local/sbin/limit-xray-quota
#!/bin/bash
QUOTA_DIR="/etc/frenet/quota"
DB_DIR="/etc/frenet/xray"
LOCK_DIR="/etc/frenet/lock"
LOG_FILE="/var/log/frenet-quota.log"
XRAY_BIN=$(command -v xray || echo "/usr/local/bin/xray")

mkdir -p "$QUOTA_DIR" "$DB_DIR" "$LOCK_DIR"

[ ! -x "$XRAY_BIN" ] && exit 0
RAW_STATS=$("$XRAY_BIN" api statsquery --server=127.0.0.1:10085 2>/dev/null)
[ -z "$RAW_STATS" ] && exit 0

declare -A USED_BYTES
while IFS='|' read -r U TOT; do
    [ -n "$U" ] && USED_BYTES["$U"]="$TOT"
done < <(echo "$RAW_STATS" | awk '
/"name":/ {
    gsub(/[",]/, "", $2)
    name=$2
}
/"value":/ {
    gsub(/[",]/, "", $2)
    val=$2+0
    if (name ~ /^user>>>/) {
        split(name, a, ">>>")
        u=a[2]
        if (u != "" && u != "default") {
            tot[u]+=val
        }
    }
}
END {
    for (u in tot) {
        printf "%s|%.0f\n", u, tot[u]
    }
}')

NEED_RESTART=0
for qf in "$QUOTA_DIR"/*.quota; do
    [ -e "$qf" ] || continue
    BASE=$(basename "$qf" .quota)
    PROTO=$(echo "$BASE" | cut -d'-' -f1)
    USER=$(echo "$BASE" | cut -d'-' -f2-)
    DB_FILE="${DB_DIR}/${PROTO}-${USER}.db"
    LOCK_FILE="${LOCK_DIR}/xray-${PROTO}-${USER}.lock"

    [ ! -f "$DB_FILE" ] && continue
    [ -f "$LOCK_FILE" ] && continue

    LIMIT=$(tr -d '[:space:]' < "$qf" 2>/dev/null)
    [[ ! "$LIMIT" =~ ^[0-9]+$ ]] && continue
    [ "$LIMIT" -le 0 ] && continue

    USED=${USED_BYTES["$USER"]:-0}
    if [ "$USED" -ge "$LIMIT" ]; then
        IFS='|' read -r _ _ CRED _ < "$DB_FILE"
        /usr/local/sbin/xray-helper del "$PROTO" "$CRED" "$USER"
        echo "0" > "$LOCK_FILE"
        NEED_RESTART=1
        echo "$(date '+%Y-%m-%d %H:%M:%S') | LOCKED | ${PROTO}/${USER} | used=${USED} | limit=${LIMIT}" >> "$LOG_FILE"
    fi
done

if [ "$NEED_RESTART" -eq 1 ]; then
    systemctl restart xray >/dev/null 2>&1 || true
fi
EOF

# 4. Skrip reset-xray-quota
cat << 'EOF' > /usr/local/sbin/reset-xray-quota
#!/bin/bash
C='\033[36m'; G='\033[32m'; R='\033[31m'; Y='\033[33m'; D='\033[90m'; N='\033[0m'; B='\033[1m'
QUOTA_DIR="/etc/frenet/quota"
DB_DIR="/etc/frenet/xray"
LOCK_DIR="/etc/frenet/lock"
XRAY_BIN=$(command -v xray || echo "/usr/local/bin/xray")

if [ -n "$1" ] && [ -n "$2" ]; then
    PROTO="${1,,}"
    USER="$2"
else
    echo -e "\n ${B}${C}RESET KUOTA & UNLOCK XRAY${N}"
    echo -e " ${D}------------------------------------------${N}"
    for qf in "$QUOTA_DIR"/*.quota; do
        [ -e "$qf" ] || continue
        BASE=$(basename "$qf" .quota)
        P=$(echo "$BASE" | cut -d'-' -f1)
        U=$(echo "$BASE" | cut -d'-' -f2-)
        ST="${G}ACTIVE${N}"
        [ -f "${LOCK_DIR}/xray-${P}-${U}.lock" ] && ST="${R}LOCKED${N}"
        LIM_GB=$(awk -v b="$(cat "$qf" 2>/dev/null || echo 0)" 'BEGIN { printf "%.2f", b/1073741824 }')
        printf " - %-14s [%s] Limit: %s GB | %b\n" "$U" "$P" "$LIM_GB" "$ST"
    done
    echo -e " ${D}------------------------------------------${N}"
    read -p " Protokol (vmess/vless/trojan): " PROTO
    PROTO="${PROTO,,}"
    read -p " Username                      : " USER
fi

DB_FILE="${DB_DIR}/${PROTO}-${USER}.db"
LOCK_FILE="${LOCK_DIR}/xray-${PROTO}-${USER}.lock"
if [ ! -f "$DB_FILE" ]; then
    echo -e " ${R}[!] Akun ${PROTO}/${USER} tidak ditemukan.${N}"
    exit 1
fi

# Reset counter stats user di API Xray
"$XRAY_BIN" api stats --server=127.0.0.1:10085 -name "user>>>${USER}>>>traffic>>>uplink" -reset >/dev/null 2>&1 || true
"$XRAY_BIN" api stats --server=127.0.0.1:10085 -name "user>>>${USER}>>>traffic>>>downlink" -reset >/dev/null 2>&1 || true

IFS='|' read -r _ _ CRED _ < "$DB_FILE"
/usr/local/sbin/xray-helper add "$PROTO" "$CRED" "$USER"
rm -f "$LOCK_FILE"
systemctl restart xray >/dev/null 2>&1 || true

echo -e " ${G}[OK] Kuota ${Y}${PROTO}/${USER}${G} di-reset & akun di-unlock!${N}"
EOF

chmod +x /usr/local/sbin/set-xray-quota /usr/local/sbin/limit-xray-quota /usr/local/sbin/reset-xray-quota

# 5. Systemd service watcher kuota
cat << 'EOF' > /etc/systemd/system/frenet-quota.service
[Unit]
Description=Sanggar FRENET Xray Quota Auto-Lock Watcher
After=network.target xray.service

[Service]
Type=simple
ExecStart=/bin/bash -c 'while true; do /usr/local/sbin/limit-xray-quota >/dev/null 2>&1; sleep 30; done'
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable frenet-quota
systemctl restart frenet-quota

echo " [OK] Patch Xray Quota Auto-Lock terpasang & aktif!"
echo "      - set-xray-quota   : atur kuota (GB)"
echo "      - limit-xray-quota : cek & auto-lock (tiap 30 detik)"
echo "      - reset-xray-quota : reset counter & unlock"
echo "      - Log              : /var/log/frenet-quota.log"
