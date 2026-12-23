#!/bin/bash
set -e

if [ "$(id -u)" -ne 0 ]; then
    echo "Script ini harus dijalankan sebagai root!"
    exit 1
fi

echo "=========================================================="
echo " PATCH SANGGAR FRENET - SSH IP AUTO-LOCK (5 MENIT)"
echo "=========================================================="

mkdir -p /etc/frenet/ssh /etc/frenet/xray /etc/frenet/lock

# 1. Helper ubah limit IP user SSH (misal: set-ssh-limit budi 1)
cat << 'EOF' > /usr/local/sbin/set-ssh-limit
#!/bin/bash
C='\033[36m'; G='\033[32m'; R='\033[31m'; Y='\033[33m'; D='\033[90m'; N='\033[0m'; B='\033[1m'
DB_DIR="/etc/frenet/ssh"

if [ -n "$1" ] && [ -n "$2" ]; then
    U="$1"
    LIM="$2"
else
    echo -e "\n ${B}${C}SET LIMIT IP USER SSH${N}"
    echo -e " ${D}------------------------------------------${N}"
    for f in "$DB_DIR"/*.db; do
        [ -e "$f" ] || continue
        IFS='|' read -r un _ exp lim < "$f"
        printf " - %-14s | Exp: %-10s | Limit: %s IP\n" "$un" "$exp" "${lim:-2}"
    done
    echo -e " ${D}------------------------------------------${N}"
    read -p " Username       : " U
    read -p " Limit IP baru  : " LIM
fi

DB_FILE="${DB_DIR}/${U}.db"
if [ ! -f "$DB_FILE" ]; then
    echo -e " ${R}[!] Akun SSH '${U}' tidak ditemukan.${N}"
    exit 1
fi

if ! [[ "$LIM" =~ ^[0-9]+$ ]]; then
    echo -e " ${R}[!] Limit IP harus berupa angka (contoh: 1, 2, 0=unlimited).${N}"
    exit 1
fi

IFS='|' read -r UN PW EXP _ < "$DB_FILE"
echo "${UN}|${PW}|${EXP}|${LIM}" > "$DB_FILE"
echo -e " ${G}[OK] Limit IP user ${Y}${U}${G} diubah menjadi ${C}${LIM} IP${G}.${N}"
EOF

# 2. Update limit-ssh-ip: auto-lock 5 menit (300 detik) + log
cat << 'EOF' > /usr/local/sbin/limit-ssh-ip
#!/bin/bash
DB_DIR="/etc/frenet/ssh"
XDB_DIR="/etc/frenet/xray"
LOCK_DIR="/etc/frenet/lock"
LOG_FILE="/var/log/frenet-iplimit.log"
LOCK_DURATION=300  # 5 menit (300 detik)

mkdir -p "$DB_DIR" "$XDB_DIR" "$LOCK_DIR"

NOW=$(date +%s)

# Auto-unlock SSH yang sudah melewati 5 menit
for lf in "$LOCK_DIR"/*.lock; do
    [ -e "$lf" ] || continue
    BN=$(basename "$lf" .lock)
    [[ "$BN" == xray-* ]] && continue
    UNLOCK_AT=$(cat "$lf" 2>/dev/null || echo 0)
    if [ "$UNLOCK_AT" -gt 0 ] && [ "$NOW" -ge "$UNLOCK_AT" ]; then
        passwd -u "$BN" >/dev/null 2>&1 || true
        rm -f "$lf"
        echo "$(date '+%Y-%m-%d %H:%M:%S') | UNLOCKED | ssh/${BN}" >> "$LOG_FILE"
    fi
done

# Auto-unlock Xray yang waktunya habis
NEED_RESTART_XRAY=0
for lf in "$LOCK_DIR"/xray-*.lock; do
    [ -e "$lf" ] || continue
    UNLOCK_AT=$(cat "$lf" 2>/dev/null || echo 0)
    if [ "$UNLOCK_AT" -gt 0 ] && [ "$NOW" -ge "$UNLOCK_AT" ]; then
        BASE=$(basename "$lf" .lock)
        P=$(echo "$BASE" | cut -d'-' -f2)
        U=$(echo "$BASE" | cut -d'-' -f3-)
        F="$XDB_DIR/${P}-${U}.db"
        if [ -f "$F" ]; then
            IFS='|' read -r _ _ CRED _ < "$F"
            /usr/local/sbin/xray-helper add "$P" "$CRED" "$U" && NEED_RESTART_XRAY=1
        fi
        rm -f "$lf"
        echo "$(date '+%Y-%m-%d %H:%M:%S') | UNLOCKED | ${P}/${U}" >> "$LOG_FILE"
    fi
done
[ "$NEED_RESTART_XRAY" -eq 1 ] && systemctl restart xray >/dev/null 2>&1 || true

# Cek jumlah IP unik per user SSH
declare -A USER_IPS
while read -r _pid U IPS; do
    [ -z "$U" ] || [ -z "$IPS" ] && continue
    case " ${USER_IPS[$U]} " in *" $IPS "*) ;; *) USER_IPS[$U]="${USER_IPS[$U]} $IPS" ;; esac
done < <(/usr/local/sbin/ssh-conn-list)

for df in "$DB_DIR"/*.db; do
    [ -e "$df" ] || continue
    IFS='|' read -r U P EXP LIM < "$df"
    [ -z "$U" ] && continue
    LIM=${LIM:-0}
    [ "$LIM" -le 0 ] && continue

    IP_LIST=$(echo "${USER_IPS[$U]}" | xargs)
    [ -z "$IP_LIST" ] && continue

    IP_COUNT=$(echo "$IP_LIST" | wc -w)
    if [ "$IP_COUNT" -gt "$LIM" ]; then
        UNLOCK_AT=$(( $(date +%s) + LOCK_DURATION ))
        echo "$UNLOCK_AT" > "${LOCK_DIR}/${U}.lock"
        passwd -l "$U" >/dev/null 2>&1 || true
        pkill -KILL -u "$U" >/dev/null 2>&1 || true
        echo "$(date '+%Y-%m-%d %H:%M:%S') | LOCKED | ssh/${U} | ip_count=${IP_COUNT} > limit=${LIM} | ips=[${IP_LIST}] | unlock_in=5m" >> "$LOG_FILE"
    fi
done
EOF

chmod +x /usr/local/sbin/set-ssh-limit /usr/local/sbin/limit-ssh-ip

# 3. Pastikan service frenet-iplimit aktif
cat << 'EOF' > /etc/systemd/system/frenet-iplimit.service
[Unit]
Description=Sanggar FRENET SSH IP Limit & Auto Lock/Unlock (5 Menit)
After=network.target dropbear.service ssh.service xray.service

[Service]
Type=simple
ExecStart=/bin/bash -c 'while true; do /usr/local/sbin/limit-ssh-ip >/dev/null 2>&1; sleep 5; done'
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable frenet-iplimit
systemctl restart frenet-iplimit

echo " [OK] SSH IP Auto-Lock 5 Menit aktif!"
echo "      - Durasi lock      : 5 menit (300 detik), lalu auto-unlock"
echo "      - Cek tiap         : 5 detik"
echo "      - Ubah limit user  : set-ssh-limit <user> <jumlah_ip>"
echo "      - Log aktivitas    : /var/log/frenet-iplimit.log"
