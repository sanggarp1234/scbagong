#!/usr/bin/env python3
import socket, threading, time

RES = b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n'

HTTP_STARTS = (
    b'GET ', b'POST ', b'HEAD ', b'PUT ', b'PATCH ', b'DELETE ',
    b'OPTIONS ', b'CONNECT ', b'GET-RAY ', b'BMOVE ', b'HTTP/1.'
)

def strip_leading_http(data: bytes) -> bytes:
    if not data:
        return b''
    for marker in (b'SSH-2.0-', b'SSH-1.'):
        idx = data.find(marker)
        if idx != -1:
            return data[idx:]

    out = bytearray()
    for line in data.splitlines(keepends=True):
        s = line.lstrip(b'\r\n ')
        u = s.upper()
        if any(u.startswith(p) for p in HTTP_STARTS):
            continue
        # Hanya buang baris header HTTP jika baris tersebut ASCII murni berformat Nama-Header: nilai
        if b':' in s and line.endswith(b'\r\n'):
            hn, hv = s.split(b':', 1)
            hn = hn.strip()
            if hn and all(c in b'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-' for c in hn):
                try:
                    hv.decode('ascii')
                    continue
                except UnicodeDecodeError:
                    pass
        out.extend(line)
    return bytes(out)

def pump(src, dst, stop_evt, is_early_ssh=False):
    try:
        src.settimeout(None)
        dst.settimeout(None)
        first = True
        while not stop_evt.is_set():
            data = src.recv(65536)
            if not data:
                break
            if first and is_early_ssh:
                first = False
                data = strip_leading_http(data)
                if not data:
                    continue
            dst.sendall(data)
    except (BrokenPipeError, ConnectionResetError, OSError):
        pass
    finally:
        stop_evt.set()

def hdl(c):
    dst = None
    stop_evt = threading.Event()
    try:
        c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        c.settimeout(15)
        buf = bytearray()
        while b'\r\n\r\n' not in buf and len(buf) < 65536:
            ch = c.recv(4096)
            if not ch:
                return
            buf.extend(ch)

        raw_buf = bytes(buf)
        _, rem = raw_buf.split(b'\r\n\r\n', 1) if b'\r\n\r\n' in raw_buf else (raw_buf, b'')

        c.settimeout(0.2)
        extra = bytearray()
        try:
            while len(extra) < 65536:
                ch = c.recv(4096)
                if not ch:
                    break
                extra.extend(ch)
                if b'SSH-' in extra:
                    break
        except socket.timeout:
            pass
        except OSError:
            pass

        dst = socket.create_connection(('127.0.0.1', 22), timeout=10)
        dst.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)

        c.sendall(RES)
        time.sleep(0.03)

        early = strip_leading_http(rem + bytes(extra))
        if early:
            try:
                dst.sendall(early)
            except OSError:
                return

        t1 = threading.Thread(target=pump, args=(c, dst, stop_evt, True), daemon=True)
        t2 = threading.Thread(target=pump, args=(dst, c, stop_evt, False), daemon=True)
        t1.start()
        t2.start()

        while not stop_evt.is_set() and (t1.is_alive() or t2.is_alive()):
            stop_evt.wait(1.0)
    except (BrokenPipeError, ConnectionResetError, OSError):
        pass
    finally:
        stop_evt.set()
        for k in (c, dst):
            if k:
                try:
                    k.shutdown(socket.SHUT_RDWR)
                except Exception:
                    pass
                try:
                    k.close()
                except Exception:
                    pass

srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(('127.0.0.1', 8080))
srv.listen(512)

while True:
    try:
        c, _ = srv.accept()
        threading.Thread(target=hdl, args=(c,), daemon=True).start()
    except Exception:
        time.sleep(0.1)
