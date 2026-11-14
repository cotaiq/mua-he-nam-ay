"""Fit and split the Meshy chest, preserving its PBR maps and adding a lining.

    python -I tools/chest/prepare.py artifacts/chest/source_model/model.glb assets/meshy/chest

The seam (model Y = 0.25) was measured on the orthographic inspection views.
The output is already in metres, front +Z, with the lid origin on its back hinge.
"""
import json
import math
from pathlib import Path
import struct
import sys
import zlib

SEAM = 0.25
SIZE = (0.64, 0.54, 0.42)


def normalize(v):
    length = math.sqrt(sum(x * x for x in v))
    return tuple(x / max(length, 1e-12) for x in v)


def clip(triangle, height, above, axis=1):
    result = []
    previous = triangle[-1]
    previous_in = previous[0][axis] >= height if above else previous[0][axis] <= height
    for vertex in triangle:
        inside = vertex[0][axis] >= height if above else vertex[0][axis] <= height
        if inside != previous_in:
            t = (height - previous[0][axis]) / (vertex[0][axis] - previous[0][axis])
            result.append(tuple(tuple(a + (b - a) * t for a, b in zip(x, y))
                                for x, y in zip(previous, vertex)))
        if inside:
            result.append(vertex)
        previous, previous_in = vertex, inside
    return [result[0:1] + result[i:i + 2] for i in range(1, len(result) - 1)]


def image_png(path):
    # A quiet wood-grain texture for uncarved inner boards (not another AI task).
    width = height = 256
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            u, v = x / width, y / height
            grain = math.sin(u * 210 + 3 * math.sin(v * 9) + math.sin(u * 17 + v * 5))
            broad = math.sin(u * 35 + math.sin(v * 6))
            fine = math.sin(u * 710 + math.sin(v * 21))
            k = 1 + 0.13 * grain + 0.07 * broad + 0.025 * fine
            rows.extend(max(0, min(255, round(c * k))) for c in (97, 57, 29))

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))

    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
                     + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))


def main(source, out):
    raw = source.read_bytes()
    magic, version, total = struct.unpack_from('<4sII', raw)
    if magic != b'glTF' or version != 2 or total != len(raw):
        raise ValueError('Expected a complete GLB 2 model')
    length, kind = struct.unpack_from('<II', raw, 12)
    if kind != 0x4E4F534A:
        raise ValueError('Missing GLB JSON')
    doc = json.loads(raw[20:20 + length])
    binary_length, kind = struct.unpack_from('<II', raw, 20 + length)
    if kind != 0x004E4942:
        raise ValueError('Missing GLB binary')
    binary = raw[28 + length:28 + length + binary_length]
    if len(doc['nodes']) != 1 or any(k in doc['nodes'][0] for k in ('matrix', 'translation', 'rotation', 'scale')):
        raise ValueError('Source is no longer the measured single, untransformed chest mesh')
    if len(doc['meshes']) != 1 or len(doc['meshes'][0]['primitives']) != 1:
        raise ValueError('Source geometry changed; measure it again before preparing')

    def accessor(index):
        a = doc['accessors'][index]
        view = doc['bufferViews'][a['bufferView']]
        if 'sparse' in a or view.get('buffer', 0) != 0:
            raise ValueError('Unsupported sparse or external buffer')
        scalar = {5123: 'H', 5125: 'I', 5126: 'f'}[a['componentType']]
        count = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]
        fmt = '<' + scalar * count
        stride = view.get('byteStride', struct.calcsize(fmt))
        offset = view.get('byteOffset', 0) + a.get('byteOffset', 0)
        return [struct.unpack_from(fmt, binary, offset + i * stride) for i in range(a['count'])]

    primitive = doc['meshes'][0]['primitives'][0]
    positions = accessor(primitive['attributes']['POSITION'])
    normals = accessor(primitive['attributes']['NORMAL'])
    uvs = accessor(primitive['attributes']['TEXCOORD_0'])
    indices = [x[0] for x in accessor(primitive['indices'])]
    lo = tuple(min(p[i] for p in positions) for i in range(3))
    hi = tuple(max(p[i] for p in positions) for i in range(3))
    scale = tuple(SIZE[i] / (hi[i] - lo[i]) for i in range(3))
    centre = ((lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2)
    seam = (SEAM - lo[1]) * scale[1]
    hinge = (0, seam, -0.2)
    vertices = [(tuple((p[i] - centre[i]) * scale[i] for i in range(3)),
                 normalize(tuple(n[i] / scale[i] for i in range(3))), uv)
                for p, n, uv in zip(positions, normals, uvs)]
    body, lid = [], []
    for i in range(0, len(indices), 3):
        triangle = [vertices[j] for j in indices[i:i + 3]]
        body.extend(clip(triangle, seam, False))
        lid.extend(clip(triangle, seam, True))

    # The generated closed prop includes a thin board across the lid seam.
    # Subtract the cavity exactly; dropping whole triangles leaves slivers over the gold.
    hollow_body = []
    for triangle in body:
        remaining = [triangle]
        for axis, edge, above in [(0, -0.287, True), (0, 0.287, False),
                                  (2, -0.174, True), (2, 0.174, False), (1, 0.055, True)]:
            inside = []
            for piece in remaining:
                hollow_body.extend(clip(piece, edge, not above, axis))
                inside.extend(clip(piece, edge, above, axis))
            remaining = inside
        # Everything still inside belongs to the unwanted cap.
    body = hollow_body
    inner_body, inner_lid = [], []

    def face(target, points, normal):
        # glTF uses counter-clockwise faces. The lining faces the hollow inside.
        a, b, c = points[:3]
        ab = tuple(b[i] - a[i] for i in range(3))
        ac = tuple(c[i] - a[i] for i in range(3))
        cross = (ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0])
        if sum(cross[i] * normal[i] for i in range(3)) < 0:
            points = list(reversed(points))
        for i in range(1, len(points) - 1):
            target.append([(p, normal, (p[0] * 2 + p[2], p[1] * 2 + p[2] * 0.3))
                           for p in (points[0], points[i], points[i + 1])])

    x, z, bottom = 0.287, 0.174, 0.055
    face(inner_body, [(-x, bottom, -z), (x, bottom, -z), (x, bottom, z), (-x, bottom, z)], (0, 1, 0))
    for sign in (-1, 1):
        face(inner_body, [(sign * x, bottom, -z), (sign * x, seam, -z), (sign * x, seam, z), (sign * x, bottom, z)], (-sign, 0, 0))
        face(inner_body, [(-x, bottom, sign * z), (x, bottom, sign * z), (x, seam, sign * z), (-x, seam, sign * z)], (0, 0, -sign))
        # The lip bridges the newly cut shell to its inner boards, never closes the opening.
        face(inner_body, [(sign * x, seam, -z), (sign * 0.31, seam, -0.199), (sign * 0.31, seam, 0.199), (sign * x, seam, z)], (0, 1, 0))
        face(inner_body, [(-x, seam, sign * z), (x, seam, sign * z), (0.31, seam, sign * 0.199), (-0.31, seam, sign * 0.199)], (0, 1, 0))

    # A barrel-vault underside and two wooden end panels, matching the curved lid.
    arc = [(seam + math.sin(i * math.pi / 32) * 0.154, math.cos(i * math.pi / 32) * 0.179) for i in range(33)]
    for i in range(32):
        ya, za = arc[i]
        yb, zb = arc[i + 1]
        angle = (i + 0.5) * math.pi / 32
        normal = normalize((0, -math.sin(angle) / 0.154, -math.cos(angle) / 0.179))
        face(inner_lid, [(-x, ya, za), (x, ya, za), (x, yb, zb), (-x, yb, zb)], normal)
        for sign in (-1, 1):
            face(inner_lid, [(sign * x, seam, 0), (sign * x, ya, za), (sign * x, yb, zb)], (-sign, 0, 0))
    for sign in (-1, 1):
        face(inner_lid, [(sign * x, seam, -0.179), (sign * 0.31, seam, -0.199), (sign * 0.31, seam, 0.199), (sign * x, seam, 0.179)], (0, -1, 0))
        face(inner_lid, [(-x, seam, sign * 0.179), (x, seam, sign * 0.179), (0.31, seam, sign * 0.199), (-0.31, seam, sign * 0.199)], (0, -1, 0))

    out.mkdir(parents=True, exist_ok=True)
    image_names = ['chest_normal.png', 'chest_color.jpg', 'chest_metal_roughness.jpg']
    for image, name in zip(doc['images'], image_names):
        view = doc['bufferViews'][image['bufferView']]
        offset = view.get('byteOffset', 0)
        (out / name).write_bytes(binary[offset:offset + view['byteLength']])
    image_png(out / 'chest_lining.png')
    materials = [doc['materials'][0], {
        'name': 'Inner wood', 'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 3}, 'metallicFactor': 0, 'roughnessFactor': 0.88,
        },
    }]
    materials[0]['doubleSided'] = False
    document = {
        'asset': {'version': '2.0', 'generator': 'tools/chest/prepare.py; Meshy MCP antique chest'},
        'scene': 0, 'scenes': [{'nodes': [0, 1]}],
        'nodes': [{'name': 'ChestBody', 'mesh': 0}, {'name': 'ChestLid', 'mesh': 1, 'translation': hinge}],
        'meshes': [], 'materials': materials,
        'images': [{'uri': n} for n in image_names + ['chest_lining.png']],
        'textures': doc['textures'] + [{'source': 3}],
        'bufferViews': [], 'accessors': [], 'buffers': [],
    }
    if 'samplers' in doc:
        document['samplers'] = doc['samplers']
    data = bytearray()

    def attribute(values, dimensions):
        while len(data) % 4:
            data.append(0)
        offset = len(data)
        for value in values:
            data.extend(struct.pack('<' + 'f' * dimensions, *value))
        view = len(document['bufferViews'])
        document['bufferViews'].append({'buffer': 0, 'byteOffset': offset, 'byteLength': len(data) - offset, 'target': 34962})
        a = {'bufferView': view, 'componentType': 5126, 'count': len(values), 'type': 'VEC' + str(dimensions)}
        if dimensions == 3:
            a['min'] = [min(v[i] for v in values) for i in range(dimensions)]
            a['max'] = [max(v[i] for v in values) for i in range(dimensions)]
        document['accessors'].append(a)
        return len(document['accessors']) - 1

    for name, shells, origin in [('ChestBody', (body, inner_body), (0, 0, 0)), ('ChestLid', (lid, inner_lid), hinge)]:
        primitives = []
        for material, triangles in enumerate(shells):
            points = [v for triangle in triangles for v in triangle]
            local = [tuple(v[0][i] - origin[i] for i in range(3)) for v in points]
            primitives.append({'attributes': {
                'POSITION': attribute(local, 3),
                'NORMAL': attribute([normalize(v[1]) for v in points], 3),
                'TEXCOORD_0': attribute([v[2] for v in points], 2),
            }, 'material': material})
        document['meshes'].append({'name': name, 'primitives': primitives})
    document['buffers'] = [{'byteLength': len(data)}]
    encoded = json.dumps(document, separators=(',', ':')).encode('utf-8')
    encoded += b' ' * (-len(encoded) % 4)
    data.extend(b'\0' * (-len(data) % 4))
    glb = struct.pack('<4sII', b'glTF', 2, 28 + len(encoded) + len(data))
    glb += struct.pack('<II', len(encoded), 0x4E4F534A) + encoded
    glb += struct.pack('<II', len(data), 0x004E4942) + data
    (out / 'treasure_chest.glb').write_bytes(glb)
    print('FITTED', SIZE, 'HINGE', hinge, 'TRIANGLES', len(body) + len(lid) + len(inner_body) + len(inner_lid))
    print('WROTE', out / 'treasure_chest.glb')


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
