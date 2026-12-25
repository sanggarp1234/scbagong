#!/usr/bin/env python3
import socket, threading, time

RES = b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n'

HTTP_STARTS = (
    b'GET ', b'POST ', b'HEAD ', b'PUT ', b'PATCH ', b'DELETE ',
    b'OPTIONS ', b'CONNECT ', b'GET-RAY ', b'BMOVE ', b'HTTP/1.'
)

def tune_sock(sock, bufsize=262144):
    try:
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    except OSError:
        pass
    for opt in (socket.SO_RCVBUF, socket.SO_SNDBUF):
        try:
            sock.setsockopt(socket.SOL_SOCKET, opt, bufsize)
        except OSError:
            pass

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

def pump(src, dst, stop_evt):
    try:
        src.settimeout(None)
        dst.settimeout(None)
        while not stop_evt.is_set():
            data = src.recv(65536)
            if not data:
                break
            dst.sendall(data)
    except (BrokenPipeError, ConnectionResetError, OSError):
        pass
    finally:
        stop_evt.set()

def hdl(c):
    dst = None
    stop_evt = threading.Event()
    try:
        tune_sock(c)
        c.settimeout(5)
        buf = bytearray()
        while len(buf) < 16384:
            try:
                ch = c.recv(4096)
            except socket.timeout:
                break
            if not ch:
                return
            buf.extend(ch)
            if b'\r\n\r\n' in buf or b'SSH-' in buf:
                break

        raw_buf = bytes(buf)
        if b'\r\n\r\n' in raw_buf:
            _, rem = raw_buf.split(b'\r\n\r\n', 1)
        else:
            rem = raw_buf

        # Cek cepat sisa payload early-data (maks 1x non-blocking/singkat)
        c.settimeout(0.05)
        extra = b''
        try:
            extra = c.recv(8192)
        except (socket.timeout, OSError):
            pass

        dst = socket.create_connection(('127.0.0.1', 22), timeout=5)
        tune_sock(dst)

        c.sendall(RES)

        early = strip_leading_http(rem + extra)
        if early:
            dst.sendall(early)

        t1 = threading.Thread(target=pump, args=(c, dst, stop_evt), daemon=True)
        t2 = threading.Thread(target=pump, args=(dst, c, stop_evt), daemon=True)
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

def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(('127.0.0.1', 8080))
    srv.listen(1024)
    while True:
        try:
            c, _ = srv.accept()
            threading.Thread(target=hdl, args=(c,), daemon=True).start()
        except OSError:
            time.sleep(0.05)

if __name__ == '__main__':
    main()
