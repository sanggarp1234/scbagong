

cat <<'EOF' >> /root/README.md

## Catatan Cache & Migrasi
- Jika masih ada sisa referensi lama, hapus cache `/etc/frenet-net.cache` setelah migrasi ke `/etc/sanggar-net.cache`.
- File backup `*.bak-*` di `/usr/local/sbin/` sebaiknya tidak di-commit ke Git.
