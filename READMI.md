cat << 'EOF' > /root/frenet/README.md
# SANGGAR FRENET — VPS Installer & Management

Script instalasi dan manajemen server untuk **Ubuntu 22.04.5 LTS** dengan pemisahan direktori, cache, dan cron agar tidak bentrok dengan instalasi lama.

## Baseline Rilis (Draft)
- File: `/root/frenet/core-frenet.sh`
- SHA-256: `393f2789243557f8471f5a4572d845fcd96b181bbf908add2edbe76e1914dbae`
- Hardening: izin log Xray diperketat (`750` / `640`), sintaks terverifikasi (`bash -n`).

## Prasyarat
- OS: Ubuntu 22.04.5 LTS (akses `root`).
- IP VPS sudah terdaftar di daftar izin (jika memakai sistem lisensi/expiry).
- Backup dulu jika VPS sebelumnya pernah terpasang script lama.

## Langkah  ( Baru)
1. Ambil script & verifikasi hash:
   ```bash
   cd /root && chmod +x /root/frenet/core-frenet.sh && bash /root/frenet/core-frenet.sh

## Langkah  ( newisnstll)
1. Ambil script & verifikasi hash:
   ```bash
   SHA=$(curl -fsSL -H "Cache-Control: no-cache" "https://api.github.com/repos/sanggarp1234/scbagong/commits/main" | grep -m1 '"sha"' | cut -d'"' -f4)
URL="https://raw.githubusercontent.com/sanggarp1234/scbagong/${SHA:-main}/core.sh?ts=$(date +%s)"
curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" "$URL" -o /tmp/core-test.sh
chmod +x /tmp/core-test.sh
bash -n /tmp/core-test.sh && echo "SYNTAX_OK"
grep -nE "Quota \(GB,0=unli\)|Region    : \\\$\{REGION\}|Limit IP  : \\\$\{LIM\} IP" /tmp/core-test.sh
bash /tmp/core-test.sh


