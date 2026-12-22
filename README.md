# SANGGAR FRENET — VPS Installer & Management

Script instalasi dan manajemen server untuk **Ubuntu 22.04.5 LTS** dengan pemisahan direktori, cache, dan cron agar tidak bentrok dengan instalasi lama.

## Prasyarat
- OS: Ubuntu 22.04.5 LTS (akses `root`).
- IP VPS sudah terdaftar di daftar izin (jika memakai sistem lisensi/expiry) agar tidak berstatus `EXPAIRED`.
- Backup dulu jika VPS sebelumnya pernah terpasang script lama.

## Struktur Direktori
- Script kerja: `/root/frenet/core-frenet.sh`
- Backup & arsip pembersihan: `/root/src/motd_bak/`
- Cache & state: `/etc/frenet*`, `/run/frenet-ws`
- Cron terpisah: `/etc/cron.d/frenet-*`

## Langkah Install (VPS Baru)
1. Buat folder dan ambil file dari repository (sesuaikan `USER/REPO` dan branch `main`):
   ```bash
   mkdir -p /root/frenet /root/src/motd_bak && \
   curl -fsSL [https://raw.githubusercontent.com/sanggarp1234/scbagong/main/core.sh](https://raw.githubusercontent.com/sanggarp1234/scbagong/main/core.sh) -o /root/frenet/core-frenet.sh && \
   chmod +x /root/frenet/core-frenet.sh
