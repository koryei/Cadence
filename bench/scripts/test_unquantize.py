#!/usr/bin/env python3
"""Checks unquantize.cpp with a tiny model whose weights are known. Needs only a C++ compiler."""
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).with_name("unquantize.cpp")


def tensor(name, kind, sizes, data):
    return struct.pack("<3i", len(sizes), len(name), kind) + struct.pack(f"<{len(sizes)}i", *sizes) + name + data


def head(stored):
    """Header, one sound filter value and a vocabulary of one word."""
    return struct.pack("<12I", 0x67676D6C, *range(1, 11), stored) + struct.pack("<2if", 1, 1, 0.5) + struct.pack("<2i", 1, 2) + b"hi"


def q5(scale, lowest, levels):
    fifth = sum((level >> 4) << i for i, level in enumerate(levels))
    low = bytes((levels[i] & 15) | ((levels[i + 16] & 15) << 4) for i in range(16))
    return struct.pack("<2eI", scale, lowest, fifth) + low


class Unquantize(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.tool = Path(cls.folder.name) / "unquantize"
        subprocess.run(["c++", "-std=c++17", "-O2", "-Wall", "-Wextra", "-Werror", "-o", cls.tool, SOURCE], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def run_on(self, model):
        source, result = Path(self.folder.name) / "in.bin", Path(self.folder.name) / "out.bin"
        source.write_bytes(model)
        result.unlink(missing_ok=True)
        run = subprocess.run([self.tool, source, result], capture_output=True, text=True)
        return run, result.read_bytes() if result.exists() else None

    def test_every_weight_is_expanded_and_the_rest_is_kept(self):
        levels = [(7 * i) % 32 for i in range(32)]  # every level once, so both halves and the fifth bit count
        steps = [4 * i - 64 for i in range(32)]
        plain = tensor(b"bias", 0, [2], struct.pack("<2f", 1.5, -2.5))
        run, result = self.run_on(
            head(1009) + tensor(b"five", 7, [32, 1], q5(0.25, -4.0, levels)) + plain
            + tensor(b"eight", 8, [32, 1], struct.pack("<e32b", 0.5, *steps)))
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(
            result,
            head(1) + tensor(b"five", 1, [32, 1], struct.pack("<32e", *(0.25 * v - 4 for v in levels))) + plain
            + tensor(b"eight", 1, [32, 1], struct.pack("<32e", *(0.5 * v for v in steps))))

    def test_a_bad_file_leaves_no_result(self):
        whole = head(2007) + tensor(b"eight", 8, [32, 1], struct.pack("<e32b", 0.5, *range(32)))
        for name, model in [("cut short", whole[:-1]), ("not quantized", head(1) + tensor(b"a", 1, [2], b"\0" * 4)),
                            ("unknown type", head(1) + tensor(b"a", 2, [32], b"\0" * 18)), ("not a model", b"RIFF" * 20)]:
            with self.subTest(name):
                run, result = self.run_on(model)
                self.assertNotEqual(run.returncode, 0)
                self.assertIsNone(result)


if __name__ == "__main__":
    unittest.main()
