import io
import importlib.util
import secrets
from pathlib import Path

import pytest

spec = importlib.util.spec_from_file_location("backup", Path(__file__).resolve().parents[1] / "scripts" / "backup.py")
backup = importlib.util.module_from_spec(spec); spec.loader.exec_module(backup)


def roundtrip(data, k, mutate=None, read_key=None):
    enc = io.BytesIO(); backup.encrypt(io.BytesIO(data), enc, k)
    raw = bytearray(enc.getvalue())
    if mutate:
        raw = mutate(raw)
    out = io.BytesIO(); backup.decrypt(io.BufferedReader(io.BytesIO(bytes(raw))), out, read_key or k)
    return out.getvalue()


@pytest.mark.parametrize("size", [0, 10, backup.CHUNK, backup.CHUNK * 2 + 7])
def test_roundtrip(size):
    data, k = secrets.token_bytes(size), secrets.token_bytes(32)
    assert roundtrip(data, k) == data


def test_wrong_key_changed_byte_and_truncation_fail():
    data, k = secrets.token_bytes(backup.CHUNK + 100), secrets.token_bytes(32)
    with pytest.raises(ValueError):
        roundtrip(data, k, read_key=secrets.token_bytes(32))
    def flip(b): b[-5] ^= 1; return b
    with pytest.raises(ValueError):
        roundtrip(data, k, flip)
    first_chunk_end = len(backup.MAGIC) + 16 + 4 + 12 + backup.CHUNK + 16
    with pytest.raises(ValueError):
        roundtrip(data, k, lambda b: b[:first_chunk_end])      # whole second chunk removed: "last" flag mismatch
