# SCBagong Auto Install Script

Skrip instalasi VPS (SSH, VMess, VLESS, Trojan) dengan fitur:
- **SSH**: Input Username, Password, Limit IP (Auto Lock 5 Menit), Quota (GB, 0=unli), Durasi (hari), serta notifikasi Telegram.
- **Xray (VMess / VLESS / Trojan)**: Input Nama, Limit IP, Quota (GB, 0=unli), Durasi (hari), dan deteksi **Region** otomatis sesuai IP VPS (`INDONESIA` / `SINGAPORE` / dll.) tanpa menampilkan IP VPS di nota.
- **Menu CLI (`sanggar-ui`)**: Header menampilkan `Region` otomatis serta metrik bandwidth `Harian` dan `Bulanan` berbasis `vnstat`.

## Install Bersih (Anti-Cache CDN)

Jalankan perintah ini di **VPS baru** (login sebagai `root`):

```bash
SHA=$(curl -fsSL -H "Cache-Control: no-cache" "[https://api.github.com/repos/sanggarp1234/scbagong/commits/main](https://api.github.com/repos/sanggarp1234/scbagong/commits/main)" | grep -m1 '"sha"' | cut -d'"' -f4)
URL="[https://raw.githubusercontent.com/sanggarp1234/scbagong/$](https://raw.githubusercontent.com/sanggarp1234/scbagong/$){SHA:-main}/core.sh?ts=$(date +%s)"
curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" "$URL" -o /tmp/core-test.sh
chmod +x /tmp/core-test.sh
bash -n /tmp/core-test.sh && echo "SYNTAX_OK"
bash /tmp/core-test.sh

## Catatan Overwrite & Migrasi (`sanggar-ui`)
- Backup dulu `/usr/local/sbin/menu`, `/usr/local/sbin/sanggar-ui`, dan `/usr/local/sbin/add-*` sebelum menimpa script di VPS aktif.
- Setelah migrasi ke `/etc/sanggar-net.cache`, hapus sisa `/etc/frenet-net.cache` bila ada, lalu pastikan kepemilikan `/var/log/xray` sesuai user service `xray` sebelum `systemctl restart xray`.
- File backup `*.bak-*` tidak di-commit ke Git.
