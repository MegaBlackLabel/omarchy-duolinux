"""Unix-socket server for pattern verify/set/status/reset."""
import json
import os
import socket
import socketserver
import struct

import grp


def peer_uid(conn) -> int:
    creds = conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i"))
    return struct.unpack("3i", creds)[1]


class _Handler(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline(65536)
        try:
            request = json.loads(line or b"{}")
        except ValueError:
            return
        response = self.server.dispatch(request, self.connection)
        self.wfile.write((json.dumps(response) + "\n").encode())


class PatternServer(socketserver.ThreadingUnixStreamServer):
    daemon_threads = True

    def __init__(self, path, store, root_uid=0):
        self.store = store
        self.root_uid = root_uid
        self.socket_path = path
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass
        super().__init__(path, _Handler)
        os.chmod(path, 0o660)
        try:
            os.chown(path, 0, grp.getgrnam("wheel").gr_gid)
        except (KeyError, PermissionError):
            pass

    def dispatch(self, request, connection):
        op = request.get("op")
        uid = peer_uid(connection)
        if op == "verify":
            return self.store.verify(str(request.get("pattern", "")))
        if op == "status":
            return self.store.status()
        if op == "change":
            return self.store.change(str(request.get("current", "")), str(request.get("pattern", "")))
        if op == "set":
            pattern = str(request.get("pattern", ""))
            force = bool(request.get("force"))
            if self.store.status()["pattern"] and not (force and uid == self.root_uid):
                return {"ok": False, "error": "already set"}
            try:
                self.store.set_pattern(pattern, force=force)
            except Exception as error:
                return {"ok": False, "error": str(error)}
            return {"ok": True}
        if op == "reset":
            if uid != self.root_uid:
                return {"ok": False, "error": "root only"}
            try:
                os.unlink(self.store.path)
            except FileNotFoundError:
                pass
            return {"ok": True}
        return {"ok": False, "error": "unknown op"}

    def server_close(self):
        super().server_close()
        try:
            os.unlink(self.socket_path)
        except FileNotFoundError:
            pass
