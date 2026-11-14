"""Regressions for the prepared, openable chest (no Meshy/network calls)."""
import json
from pathlib import Path
import struct
import unittest


MODEL = Path(__file__).resolve().parents[2] / 'assets/meshy/chest/treasure_chest.glb'


def meshes():
    raw = MODEL.read_bytes()
    length = struct.unpack_from('<I', raw, 12)[0]
    doc = json.loads(raw[20:20 + length])
    binary = raw[28 + length:]
    result = {}
    for mesh in doc['meshes']:
        surfaces = []
        for primitive in mesh['primitives']:
            accessor = doc['accessors'][primitive['attributes']['POSITION']]
            view = doc['bufferViews'][accessor['bufferView']]
            offset = view.get('byteOffset', 0) + accessor.get('byteOffset', 0)
            points = list(struct.iter_unpack('<fff', binary[offset:offset + accessor['count'] * 12]))
            surfaces.append([points[i:i + 3] for i in range(0, len(points), 3)])
        result[mesh['name']] = surfaces
    return result


def vertical_hits(triangles, x, z):
    hits = []
    for a, b, c in triangles:
        den = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
        if abs(den) < 1e-10:
            continue
        u = ((b[2] - c[2]) * (x - c[0]) + (c[0] - b[0]) * (z - c[2])) / den
        v = ((c[2] - a[2]) * (x - c[0]) + (a[0] - c[0]) * (z - c[2])) / den
        w = 1 - u - v
        if min(u, v, w) >= -1e-6:
            hits.append(u * a[1] + v * b[1] + w * c[1])
    return hits


class PreparedChestTests(unittest.TestCase):
    def test_open_box_has_no_generated_cap_hiding_the_loot(self):
        surfaces = meshes()['ChestBody']
        for x, z in [(0, 0), (-0.15, 0.08), (0.15, -0.08)]:
            with self.subTest(x=x, z=z):
                hits = vertical_hits([t for surface in surfaces for t in surface], x, z)
                self.assertTrue(hits, 'the wooden floor remains beneath the hollow')
                self.assertLess(max(hits), 0.06, 'the source closed-box cap must not hide the loot')


if __name__ == '__main__':
    unittest.main()
