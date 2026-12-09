"""Minimal libsodium binding for Argon2id password hashing."""
import ctypes
import ctypes.util

_lib = ctypes.CDLL(ctypes.util.find_library("sodium") or "libsodium.so")
_lib.sodium_init()

STRBYTES = 128
# Lower than libsodium INTERACTIVE: a pattern has little entropy anyway and
# the store rate-limits failures, so keep verify snappy on the Duo SoC.
# crypto_pwhash_str_verify reads the parameters back out of the hash string,
# so hashes written with the old interactive limits still verify.
OPSLIMIT_INTERACTIVE = 1
MEMLIMIT_INTERACTIVE = 16 * 1024 * 1024

_lib.crypto_pwhash_str.argtypes = [
    ctypes.c_char_p, ctypes.c_char_p, ctypes.c_ulonglong,
    ctypes.c_ulonglong, ctypes.c_size_t,
]
_lib.crypto_pwhash_str.restype = ctypes.c_int
_lib.crypto_pwhash_str_verify.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_ulonglong]
_lib.crypto_pwhash_str_verify.restype = ctypes.c_int


def hash_pattern(pattern: str) -> str:
    out = ctypes.create_string_buffer(STRBYTES)
    data = pattern.encode()
    rc = _lib.crypto_pwhash_str(out, data, len(data), OPSLIMIT_INTERACTIVE, MEMLIMIT_INTERACTIVE)
    if rc != 0:
        raise RuntimeError("libsodium hashing failed")
    return out.value.decode()


def verify_pattern(hash_str: str, pattern: str) -> bool:
    data = pattern.encode()
    return _lib.crypto_pwhash_str_verify(hash_str.encode(), data, len(data)) == 0
