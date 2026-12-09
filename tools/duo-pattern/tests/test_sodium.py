import re

from duo_pattern.sodium import hash_pattern, verify_pattern


def test_new_hashes_use_light_parameters():
    encoded = hash_pattern("1-2-3-6")
    m = re.search(r"m=(\d+)", encoded)
    t = re.search(r"t=(\d+)", encoded)
    assert m and t, encoded
    assert int(m.group(1)) <= 16384  # KiB: at most 16 MiB
    assert int(t.group(1)) <= 1
    assert verify_pattern(encoded, "1-2-3-6")
    assert not verify_pattern(encoded, "1-2-3-4")
