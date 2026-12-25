#!/bin/bash
apply_merged_restore() {
    local EXT_DIR="$1"
    local REPLACE_DOMAIN="${2:-1}"

    # Deteksi root arsip jika terbungkus 1 folder
    if [ ! -d "$EXT_DIR/etc" ] && [ ! -d "$EXT_DIR/passwd" ]; then
        local TOP_DIR
        TOP_DIR=$(find "$EXT_DIR" -mindepth 1 -maxdepth 1 -type d | head -n1)
        [ -n "$TOP_DIR" ] && EXT_DIR="$TOP_DIR"
    fi

    local PRE_BAK="/root/backup-sanggar/pre-restore-$(date +%F_%H%M%S)"
    mkdir -p "$PRE_BAK/etc/sanggar" "$PRE_BAK/etc/xray" "$PRE_BAK/etc/nginx/conf.d"
    cp -a /etc/sanggar/ssh /etc/sanggar/xray /etc/sanggar/lock "$PRE_BAK/etc/sanggar/" 2>/dev/null || true
    cp -a /etc/xray/config.json /etc/xray/domain "$PRE_BAK/etc/xray/" 2>/dev/null || true
    cp -a /etc/nginx/conf.d/sanggar.conf "$PRE_BAK/etc/nginx/conf.d/" 2>/dev/null || true

    mkdir -p /etc/sanggar/ssh /etc/sanggar/xray /etc/sanggar/lock /etc/xray

    # 1. Merge DB sanggar (timpa file yang sama + bawa user baru)
    [ -d "$EXT_DIR/etc/sanggar/ssh" ] && cp -af "$EXT_DIR/etc/sanggar/ssh/." /etc/sanggar/ssh/ 2>/dev/null || true
    [ -d "$EXT_DIR/etc/sanggar/xray" ] && cp -af "$EXT_DIR/etc/sanggar/xray/." /etc/sanggar/xray/ 2>/dev/null || true
    [ -d "$EXT_DIR/etc/sanggar/slowdns" ] && cp -af "$EXT_DIR/etc/sanggar/slowdns/." /etc/sanggar/slowdns/ 2>/dev/null || true
    [ -f "$EXT_DIR/etc/sanggar/tg-backup.conf" ] && cp -f "$EXT_DIR/etc/sanggar/tg-backup.conf" /etc/sanggar/tg-backup.conf && chmod 600 /etc/sanggar/tg-backup.conf
    [ -f "$EXT_DIR/etc/issue.net" ] && cp -f "$EXT_DIR/etc/issue.net" /etc/issue.net

    # 2. Merge user SSH dari passwd/shadow/group backup (UID >= 1000)
    python3 - <<PY
import os, subprocess

ext = os.environ.get("EXT_DIR", "$EXT_DIR")
p_bak = os.path.join(ext, "passwd", "passwd.bak")
s_bak = os.path.join(ext, "passwd", "shadow.bak")
g_bak = os.path.join(ext, "passwd", "group.bak")

def parse_map(path, idx_val):
    out = {}
    if not os.path.isfile(path):
        return out
    with open(path, "r", errors="ignore") as f:
        for line in f:
            parts = line.rstrip("\n").split(":")
            if len(parts) > idx_val and parts[0]:
                out[parts[0]] = line.rstrip("\n")
    return out

pw_map = parse_map(p_bak, 2)
sh_map = parse_map(s_bak, 1)
gr_map = parse_map(g_bak, 2)

# Baca /etc/passwd & /etc/shadow & /etc/group saat ini
def load_lines(path):
    if not os.path.isfile(path):
        return []
    with open(path, "r", errors="ignore") as f:
        return [l.rstrip("\n") for l in f if l.strip()]

cur_pw = load_lines("/etc/passwd")
cur_sh = load_lines("/etc/shadow")
cur_gr = load_lines("/etc/group")

pw_idx = {l.split(":")[0]: i for i, l in enumerate(cur_pw) if ":" in l}
sh_idx = {l.split(":")[0]: i for i, l in enumerate(cur_sh) if ":" in l}
gr_idx = {l.split(":")[0]: i for i, l in enumerate(cur_gr) if ":" in l}

merged_ssh = 0
for u, pline in pw_map.items():
    pp = pline.split(":")
    if len(pp) < 7:
        continue
    try:
        uid = int(pp[2])
    except ValueError:
        continue
    if uid < 1000 or u == "nobody":
        continue
    # Pastikan shell aman untuk SSH tunnel
    pp[6] = "/bin/false"
    npline = ":".join(pp)
    if u in pw_idx:
        cur_pw[pw_idx[u]] = npline
    else:
        pw_idx[u] = len(cur_pw)
        cur_pw.append(npline)
    if u in sh_map:
        sp = sh_map[u].split(":")
        if u in sh_idx:
            cur_sh[sh_idx[u]] = ":".join(sp)
        else:
            sh_idx[u] = len(cur_sh)
            cur_sh.append(":".join(sp))
    merged_ssh += 1

for g, gline in gr_map.items():
    gp = gline.split(":")
    if len(gp) < 3:
        continue
    try:
        gid = int(gp[2])
    except ValueError:
        continue
    if gid < 1000:
        continue
    if g in gr_idx:
        cur_gr[gr_idx[g]] = gline
    else:
        gr_idx[g] = len(cur_gr)
        cur_gr.append(gline)

if merged_ssh > 0:
    with open("/etc/passwd", "w") as f:
        f.write("\n".join(cur_pw) + "\n")
    with open("/etc/shadow", "w") as f:
        f.write("\n".join(cur_sh) + "\n")
    os.chmod("/etc/shadow", 0o640)
    with open("/etc/group", "w") as f:
        f.write("\n".join(cur_gr) + "\n")
print("MERGED_SSH_PASSWD:", merged_ssh)
PY

    # 3. Proses DB SSH *.db (update/buat user & password bila ada)
    CNT_SSH=0
    for f in /etc/sanggar/ssh/*.db; do
        [ -e "$f" ] || continue
        IFS='|' read -r U P EXP LIM < "$f"
        [ -z "$U" ] || continue
        LIM=${LIM:-2}; EXP=${EXP:-$(date -d "+7 days" +"%Y-%m-%d")}
        if id "$U" >/dev/null 2>&1; then
            usermod -e "$EXP" -s /bin/false "$U" >/dev/null 2>&1 || true
            [ -n "$P" ] && echo -e "${P}\n${P}" | passwd "$U" >/dev/null 2>&1 || true
        else
            [ -n "$P" ] && useradd -e "$EXP" -s /bin/false -M "$U" >/dev/null 2>&1 && echo -e "${P}\n${P}" | passwd "$U" >/dev/null 2>&1 || true
        fi
        passwd -u "$U" >/dev/null 2>&1 || true
        CNT_SSH=$((CNT_SSH + 1))
    done

    # 4. Merge Xray config.json (VMess/VLESS/Trojan clients di-merge/timpa by email/id)
    SRC_XRAY_CFG=""
    for cand in "$EXT_DIR/etc/xray/config.json" "$EXT_DIR/usr/local/etc/xray/config.json"; do
        [ -f "$cand" ] && SRC_XRAY_CFG="$cand" && break
    done
    if [ -n "$SRC_XRAY_CFG" ] && [ -f /etc/xray/config.json ]; then
        python3 - <<PY
import json
dst_p = "/etc/xray/config.json"
src_p = "$SRC_XRAY_CFG"
dst = json.load(open(dst_p))
src = json.load(open(src_p))

def merge_clients(dst_in, src_in):
    by_key = {}
    for c in dst_in.get("clients", []):
        k = c.get("email") or c.get("id") or c.get("password")
        if k:
            by_key[k] = c
    added = 0
    for c in src_in.get("clients", []):
        k = c.get("email") or c.get("id") or c.get("password")
        if k:
            if k not in by_key:
                added += 1
            by_key[k] = c
    dst_in["clients"] = list(by_key.values())
    return added

total_merged = 0
d_inbounds = dst.get("inbounds", [])
s_inbounds = src.get("inbounds", [])
for s_ib in s_inbounds:
    s_set = s_ib.get("settings", {})
    if "clients" not in s_set:
        continue
    s_tag = s_ib.get("tag", "")
    s_proto = s_ib.get("protocol", "")
    matched = None
    for d_ib in d_inbounds:
        if s_tag and d_ib.get("tag") == s_tag:
            matched = d_ib
            break
    if not matched:
        for d_ib in d_inbounds:
            if d_ib.get("protocol") == s_proto and "clients" in d_ib.get("settings", {}):
                matched = d_ib
                break
    if matched:
        total_merged += merge_clients(matched["settings"], s_set)
json.dump(dst, open(dst_p, "w"), indent=2)
print("MERGED_XRAY_CLIENTS:", total_merged)
PY
    fi

    CNT_XRAY=0
    if [ -x /usr/local/sbin/xray-helper ]; then
        for f in /etc/sanggar/xray/*.db; do
            [ -e "$f" ] || continue
            IFS='|' read -r P U CRED EXP < "$f"
            [ -z "$P" ] || [ -z "$CRED" ] && continue
            [ -f "/etc/sanggar/lock/xray-${P}-${U}.lock" ] && continue
            /usr/local/sbin/xray-helper add "$P" "$CRED" "$U" >/dev/null 2>&1 && CNT_XRAY=$((CNT_XRAY + 1))
        done
    fi

    # 5. Ganti domain jika diminta & tersedia di backup
    DOM_BARU=""
    for dc in "$EXT_DIR/etc/xray/domain" "$EXT_DIR/domain" "$EXT_DIR/root/domain"; do
        [ -f "$dc" ] && DOM_BARU=$(tr -d '[:space:]' < "$dc") && [ -n "$DOM_BARU" ] && break
    done
    if [ "$REPLACE_DOMAIN" = "1" ] && [ -n "$DOM_BARU" ]; then
        OLD_DOM=$(tr -d '[:space:]' < /etc/xray/domain 2>/dev/null || true)
        echo "$DOM_BARU" > /etc/xray/domain
        echo "$DOM_BARU" > /root/domain
        if [ -n "$OLD_DOM" ] && [ -f /etc/nginx/conf.d/sanggar.conf ]; then
            sed -i "s/\b${OLD_DOM//./\\.}\b/${DOM_BARU}/g" /etc/nginx/conf.d/sanggar.conf
        fi
    fi

    XRAY_USR=$(grep -h "^User=" /etc/systemd/system/xray.service /etc/systemd/system/xray.service.d/*.conf 2>/dev/null | tail -n1 | cut -d= -f2)
    XRAY_GRP=$(grep -h "^Group=" /etc/systemd/system/xray.service /etc/systemd/system/xray.service.d/*.conf 2>/dev/null | tail -n1 | cut -d= -f2)
    XRAY_USR=${XRAY_USR:-xray}; XRAY_GRP=${XRAY_GRP:-$XRAY_USR}
    chown -R "${XRAY_USR}:${XRAY_GRP}" /var/log/xray 2>/dev/null || true
    chmod 640 /var/log/xray/*.log 2>/dev/null || true

    if nginx -t >/dev/null 2>&1; then
        systemctl reload nginx 2>/dev/null || true
    else
        echo "[!] nginx -t gagal setelah ganti domain, kembalikan sanggar.conf dari backup: $PRE_BAK"
        cp -f "$PRE_BAK/etc/nginx/conf.d/sanggar.conf" /etc/nginx/conf.d/sanggar.conf
    fi
    systemctl restart xray ssh ws 2>/dev/null || true
    echo "[OK] Backup sebelum restore: $PRE_BAK | Domain aktif: $(cat /etc/xray/domain 2>/dev/null) | SSH DB: $CNT_SSH | Xray DB: $CNT_XRAY"
}
