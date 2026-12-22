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

## Langkah Install (VPS Baru)
1. Ambil script & verifikasi hash:
   ```bash
   mkdir -p /root/frenet /root/src/motd_bak && \
   curl -fsSL [https://raw.githubusercontent.com/sanggarp1234/scbagong/main/core.sh](https://raw.githubusercontent.com/sanggarp1234/scbagong/main/core.sh) -o /root/frenet/core-frenet.sh && \
   chmod +x /root/frenet/core-frenet.sh && \
   sha256sum /root/frenet/core-frenet.sh

