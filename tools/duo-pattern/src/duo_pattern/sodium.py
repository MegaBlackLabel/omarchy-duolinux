"""Minimal libsodium binding for Argon2id password hashing."""
import ctypes
import ctypes.util

_lib = ctypes.CDLL(ctypes.util.find_library("sodium") or "libsodium.so")
_lib.sodium_init()

STRBYTES = 128
OPSLIMIT_INTERACTIVE = 2
MEMLIMIT_INTERACTIVE = 64 * 1024 * 1024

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
