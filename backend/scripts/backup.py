"""Encrypted backups and recovery drills for the account database.

    .venv/bin/python scripts/backup.py backup              encrypted dump into ~/Documents/LYRA-Backups/server
    .venv/bin/python scripts/backup.py restore FILE NEWDB  decrypt and restore into a NEW database (never the live one)
    .venv/bin/python scripts/backup.py drill               backup, restore into a scratch database, compare, drop

Format: "LYRABK1\\n", a 16-byte file id, then chunks of [4-byte length][12-byte nonce][AES-256-GCM ciphertext]. Each
chunk authenticates the file id, its index and whether it is the last, so reordering, truncation, splicing between
files and any changed byte are all detected. The key (32 random bytes) comes from LYRA_BACKUP_KEY (base64) on a
server, or the macOS Keychain item "lyra-backup-key", created on first use. Keep a copy of the key somewhere other
than the backups: without it they can't be restored."""
import base64
import datetime as dt
import hashlib
import json
import os
import secrets
import struct
import subprocess
import sys
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAGIC, CHUNK = b"LYRABK1\n", 1 << 20
ROOT = Path(__file__).resolve().parents[1]
DEV = ROOT / ".devdata"
OUT = Path(os.environ.get("LYRA_BACKUP_DIR", Path.home() / "Documents" / "LYRA-Backups" / "server"))
STATUS = Path(os.environ.get("LYRA_BACKUP_STATUS_PATH", DEV / "backup-status.json"))
KEEP = int(os.environ.get("LYRA_BACKUP_KEEP", "14"))


def pg_args() -> list[str]:
    url = os.environ.get("LYRA_BACKUP_DATABASE_URL")
    return [url.replace("postgresql+psycopg://", "postgresql://")] if url else ["-h", str(DEV), "-p", "55433", "-U", "lyra"]


def key() -> bytes:
    if k := os.environ.get("LYRA_BACKUP_KEY"):
        raw = base64.b64decode(k)
    else:
        r = subprocess.run(["security", "find-generic-password", "-s", "lyra-backup-key", "-a", "lyra", "-w"], capture_output=True, text=True)
        if r.returncode != 0:
            new = base64.b64encode(secrets.token_bytes(32)).decode()
            subprocess.run(["security", "-i"], input=f'add-generic-password -s "lyra-backup-key" -a "lyra" -l "LYRA backup key" -w "{new}"\n',
                           text=True, check=True, capture_output=True)
            r = subprocess.run(["security", "find-generic-password", "-s", "lyra-backup-key", "-a", "lyra", "-w"], capture_output=True, text=True, check=True)
        raw = base64.b64decode(r.stdout.strip())
    if len(raw) != 32:
        sys.exit("The backup key must be 32 bytes.")
    return raw


def _aad(file_id: bytes, index: int, last: bool) -> bytes:
    return file_id + struct.pack(">QB", index, last)


def encrypt(src, dst, k: bytes) -> None:
    aes, file_id = AESGCM(k), secrets.token_bytes(16)
    dst.write(MAGIC + file_id)
    index, chunk = 0, src.read(CHUNK)
    while True:
        nxt = src.read(CHUNK)
        last = not nxt
        nonce = secrets.token_bytes(12)
        ct = aes.encrypt(nonce, chunk, _aad(file_id, index, last))
        dst.write(struct.pack(">I", len(ct)) + nonce + ct)
        if last:
            return
        index, chunk = index + 1, nxt


def decrypt(src, dst, k: bytes) -> None:
    """Raises ValueError on a wrong key, any changed byte, reordering or truncation."""
    if src.read(len(MAGIC)) != MAGIC:
        raise ValueError("not a LYRA backup")
    aes, file_id, index = AESGCM(k), src.read(16), 0
    while True:
        head = src.read(4)
        if len(head) < 4:
            raise ValueError("backup is truncated")
        (n,) = struct.unpack(">I", head)
        nonce, ct = src.read(12), src.read(n)
        if len(ct) < n:
            raise ValueError("backup is truncated")
        last = src.peek(1)[:1] == b"" if hasattr(src, "peek") else _at_end(src)
        try:
            dst.write(aes.decrypt(nonce, ct, _aad(file_id, index, last)))
        except Exception:
            raise ValueError("backup failed authentication (wrong key, or the file was changed)") from None
        if last:
            return
        index += 1


def _at_end(f) -> bool:
    pos = f.tell(); end = f.read(1) == b""; f.seek(pos); return end


def backup() -> Path:
    OUT.mkdir(parents=True, exist_ok=True); os.chmod(OUT, 0o700)
    stamp = dt.datetime.now(dt.UTC).strftime("%Y-%m-%dT%H%M%SZ")
    path = OUT / f"lyra-{stamp}.lyrabk"
    dump = subprocess.Popen(["pg_dump", "-Fc", "--no-owner", *pg_args(), *([] if os.environ.get("LYRA_BACKUP_DATABASE_URL") else ["lyra"])],
                            stdout=subprocess.PIPE)
    with open(path, "wb", opener=lambda p, f: os.open(p, f, 0o600)) as out:
        encrypt(dump.stdout, out, key())
    if dump.wait() != 0:
        path.unlink(missing_ok=True); sys.exit("pg_dump failed; no backup written.")
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    for old in sorted(OUT.glob("lyra-*.lyrabk"))[:-KEEP]:
        old.unlink()
    STATUS.write_text(json.dumps({"finished_at": dt.datetime.now(dt.UTC).isoformat(), "file": path.name,
                                  "bytes": path.stat().st_size, "sha256": digest}))
    print(f"Encrypted backup: {path} ({path.stat().st_size} bytes)")
    return path


def restore(path: Path, newdb: str) -> None:
    if newdb in ("lyra", "postgres", "template0", "template1"):
        sys.exit("Restore into a new database, never the live one; switch over after checking it.")
    subprocess.run(["createdb", *pg_args(), newdb], check=True)
    rest = subprocess.Popen(["pg_restore", "--no-owner", "-d", newdb, *pg_args()], stdin=subprocess.PIPE)
    with open(path, "rb") as f:
        decrypt(f, rest.stdin, key())
    rest.stdin.close()
    if rest.wait() != 0:
        sys.exit("pg_restore reported errors.")
    print(f"Restored into {newdb}.")


def counts(db: str) -> dict:
    tables = ["users", "sessions", "recovery_codes", "auth_events", "admin_audit", "system_settings", "vault_items"]
    q = " union all ".join(f"select '{t}', count(*) from {t}" for t in tables)
    out = subprocess.run(["psql", *pg_args(), "-d", db, "-Atc", q], capture_output=True, text=True, check=True).stdout
    return dict(line.split("|") for line in out.strip().splitlines())


def drill() -> None:
    path = backup()
    scratch = "lyra_drill_" + dt.datetime.now(dt.UTC).strftime("%Y%m%d%H%M%S")
    try:
        restore(path, scratch)
        live, copy = counts("lyra"), counts(scratch)
        ok = live == copy
        print("Recovery drill:", "PASSED" if ok else "FAILED", "row counts", copy)
        st = json.loads(STATUS.read_text()); st["drill"] = {"passed": ok, "at": dt.datetime.now(dt.UTC).isoformat()}
        STATUS.write_text(json.dumps(st))
        if not ok:
            sys.exit(1)
    finally:
        subprocess.run(["dropdb", *pg_args(), "--if-exists", scratch], check=False)


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "backup":
        backup()
    elif cmd == "restore" and len(sys.argv) == 4:
        restore(Path(sys.argv[2]), sys.argv[3])
    elif cmd == "drill":
        drill()
    else:
        sys.exit(__doc__)
