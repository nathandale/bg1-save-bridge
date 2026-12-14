"""Exercise the built app's converter using generated, asset-free fixtures."""

from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
import zlib


APP = Path(__file__).resolve().parents[1] / "dist/BG1 Save Bridge.app/Contents/MacOS/BG1SaveBridge"
AREA = b"ARFREE01"


def classic_game(journal=True):
    header_size, actor_size, creature_size = 0xB4, 0x160, 0x2D4
    journal_offset = header_size + actor_size + creature_size
    data = bytearray(journal_offset + (12 if journal else 0))
    data[:8] = b"GAMEV1.1"
    data[0x58:0x60] = AREA
    struct.pack_into("<II", data, 0x20, header_size, 1)
    data[header_size + 0x18:header_size + 0x20] = AREA
    struct.pack_into("<II", data, header_size + 4, header_size + actor_size, creature_size)
    data[header_size + actor_size:header_size + actor_size + 8] = b"CRE V1.0"
    if journal:
        struct.pack_into("<II", data, 0x4C, 1, journal_offset)
        struct.pack_into("<IIB", data, journal_offset, 77, 123, 2)
    return bytes(data)


def reference_game():
    data = bytearray(0xB4 + 400)
    data[:8] = b"GAMEV2.0"
    data[0x8C:0x94] = b"WORLDMAP"
    struct.pack_into("<II", data, 0x68, 0xB4, len(data))
    struct.pack_into("<I", data, 0xB4 + 0x48, len(data))
    return bytes(data)


def world_map(flags, extra=False):
    area_start, entry_size = 200, 240
    areas = [(AREA, flags)]
    if extra:
        areas.append((b"ARFREE02", 0x104))
    links = area_start + len(areas) * entry_size
    data = bytearray(links + 216)
    struct.pack_into("<8sII", data, 0, b"WMAPV1.0", 1, 16)
    struct.pack_into("<IIII", data, 16 + 0x20, len(areas), area_start, links, 1)
    for index, (name, area_flags) in enumerate(areas):
        offset = area_start + index * entry_size
        data[offset:offset + 8] = name
        struct.pack_into("<I", data, offset + 0x30, area_flags)
    return bytes(data)


def archive(entries):
    data = bytearray(b"SAV V1.0")
    for name, payload in entries:
        filename = name.encode("ascii") + b"\0"
        packed = zlib.compress(payload)
        data += struct.pack("<I", len(filename)) + filename
        data += struct.pack("<II", len(payload), len(packed)) + packed
    return data


def unpack_archive(data):
    data = memoryview(data)
    assert data[:8] == b"SAV V1.0"
    records = {}
    index = 8
    while index < len(data):
        length, = struct.unpack_from("<I", data, index)
        index += 4
        name = data[index:index + length - 1].tobytes().decode()
        index += length
        size, packed = struct.unpack_from("<II", data, index)
        index += 8
        content = zlib.decompress(data[index:index + packed])
        assert len(content) == size
        records[name] = content
        index += packed
    assert index == len(data)
    return records


class ConversionTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.classic = root / "000000001-Synthetic"
        self.reference = root / "000000027-Reference"
        self.output = root / "output"
        for folder in (self.classic, self.reference, self.output):
            folder.mkdir()
        (self.classic / "BALDUR.GAM").write_bytes(classic_game())
        (self.classic / "WORLDMAP.WMP").write_bytes(world_map(0x0F))
        (self.classic / "BALDUR.BMP").write_bytes(b"BM" + bytes(52))
        self.area = b"AREAV1.0" + bytes(276)
        (self.classic / "BALDUR.SAV").write_bytes(archive([("ARFREE01.ARE", self.area)]))
        (self.reference / "BALDUR.gam").write_bytes(reference_game())
        # Reference-only overrides must be dropped from the converted save.
        overrides = struct.pack("<4sIIIIII", b"TLK ", 2, 0, 1, 20, 3_000_001, 8) + b"Reference\0"
        (self.reference / "BALDUR.SAV").write_bytes(archive([
            ("WORLDMAP.wmp", world_map(0x102, extra=True)),
            ("DEFAULT.toh", overrides),
        ]))

    def convert(self):
        return subprocess.run(
            [str(APP), "--convert", str(self.classic), str(self.reference), str(self.output)],
            capture_output=True, text=True,
        )

    def check(self, role, folder):
        return subprocess.run([str(APP), "--check", role, str(folder)], capture_output=True, text=True)

    def test_read_checks_accept_windows_source_and_mac_reference(self):
        selections = (
            ("classic", self.classic, "Classic save verified"),
            ("reference", self.reference, "Main-campaign BG:EE reference verified"),
            ("output", self.output, "Output folder is readable and writable"),
        )
        for role, folder, expected in selections:
            with self.subTest(role=role):
                files = {path.name: path.read_bytes() for path in folder.iterdir() if path.is_file()}
                result = self.check(role, folder)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(expected, result.stdout)
                self.assertEqual(files, {path.name: path.read_bytes() for path in folder.iterdir() if path.is_file()})
        self.assertEqual(list(self.output.iterdir()), [])

    def test_read_checks_reject_a_save_parent_swapped_editions_and_slot_as_output(self):
        selections = (
            ("classic", self.classic.parent, "missing BALDUR.GAM"),
            ("classic", self.reference, "original BG1 single-player save"),
            ("reference", self.classic, "main Baldur’s Gate campaign"),
            ("output", self.reference, "individual save slot"),
        )
        for role, folder, expected in selections:
            with self.subTest(role=role, folder=folder):
                result = self.check(role, folder)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(expected, result.stderr)

    def test_reference_read_check_rejects_other_campaigns(self):
        game = self.reference / "BALDUR.gam"
        other_campaign = bytearray(game.read_bytes())
        other_campaign[0x94:0x97] = b"SOD"
        game.write_bytes(other_campaign)
        result = self.check("reference", self.reference)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("main Baldur’s Gate campaign", result.stderr)

    def test_game_records_travel_state_and_inputs(self):
        source = (self.classic / "BALDUR.GAM").read_bytes()
        reference = (self.reference / "BALDUR.gam").read_bytes()
        result = self.convert()
        self.assertEqual(result.returncode, 0, result.stderr)
        slot = self.output / "000000010-Converted Synthetic"
        self.assertEqual(Path(result.stdout.splitlines()[0]), slot)
        self.assertIn("1 party members, 1 journal entries, 1 saved areas", result.stdout)
        converted = (slot / "BALDUR.gam").read_bytes()
        self.assertEqual(converted[:8], b"GAMEV2.0")
        self.assertEqual(converted[0xB4:len(source) - 12], source[0xB4:-12])
        self.assertEqual(converted[len(source) - 12:len(source) - 3], source[-12:-3])
        self.assertEqual(converted[len(source) - 3:len(source)], b"\xff\x04\xff")
        self.assertEqual(struct.unpack_from("<I", converted, len(source) + 0x48)[0], len(converted))
        records = unpack_archive((slot / "BALDUR.SAV").read_bytes())
        self.assertEqual(records["ARFREE01.are"], self.area)
        self.assertEqual(struct.unpack_from("<I", records["WORLDMAP.wmp"], 200 + 0x30)[0], 0x10F)
        self.assertEqual(struct.unpack_from("<I", records["WORLDMAP.wmp"], 200 + 240 + 0x30)[0], 0x104)
        self.assertEqual(len(records["DEFAULT.toh"]), 20)
        self.assertEqual((self.classic / "BALDUR.GAM").read_bytes(), source)
        self.assertEqual((self.reference / "BALDUR.gam").read_bytes(), reference)

    def test_failure_leaves_no_output(self):
        save = self.classic / "BALDUR.SAV"
        save.write_bytes(save.read_bytes()[:-4])
        validation = self.check("classic", self.classic)
        self.assertEqual(validation.returncode, 1, validation.stderr)
        self.assertIn("past the end", validation.stderr)
        result = self.convert()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("past the end", result.stderr)
        self.assertEqual(list(self.output.iterdir()), [])

    def test_existing_slot_is_never_replaced(self):
        existing = self.output / "000000010-Converted Synthetic"
        existing.mkdir()
        marker = existing / "marker"
        marker.write_text("original")
        result = self.convert()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(Path(result.stdout.splitlines()[0]).name, "000000011-Converted Synthetic")
        self.assertEqual(marker.read_text(), "original")

    def test_save_without_journal(self):
        (self.classic / "BALDUR.GAM").write_bytes(classic_game(journal=False))
        (self.output / "000000001-Quick-Save").mkdir()
        result = self.convert()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("0 journal entries", result.stdout)
        self.assertEqual(Path(result.stdout.splitlines()[0]).name, "000000010-Converted Synthetic")


if __name__ == "__main__":
    unittest.main(verbosity=2)
