# Post-processes a Godot test APK: rewrites the Vulkan uses-feature attributes (required, version) from strings
# to typed values and adds the themed launcher icon from the export template. Called by build_tools/export_trial.ps1.
# python normalize_test_apk.py <exported.apk> <output.apk> [android_debug.apk template]
from pathlib import Path
import struct
import sys
import zipfile


REQUIRED = 16843406
VERSION = 16844057
NO_INDEX = 0xFFFFFFFF
THEMED_ICON = 'res/mipmap-anydpi-v26/themed_icon.xml'


def strings_from_pool(chunk):
    _, header_size, _, count, _, flags, start, _ = struct.unpack_from('<HH6I', chunk)
    utf8 = bool(flags & 0x100)
    strings = []
    for i in range(count):
        offset = start + struct.unpack_from('<I', chunk, header_size + 4 * i)[0]
        if utf8:
            offset += 2 if chunk[offset] & 0x80 else 1
            size = chunk[offset]
            offset += 1
            if size & 0x80:
                size = ((size & 0x7F) << 8) | chunk[offset]
                offset += 1
            strings.append(chunk[offset:offset + size].decode('utf-8'))
        else:
            size = struct.unpack_from('<H', chunk, offset)[0]
            offset += 2
            if size & 0x8000:
                size = ((size & 0x7FFF) << 16) | struct.unpack_from('<H', chunk, offset)[0]
                offset += 2
            strings.append(chunk[offset:offset + 2 * size].decode('utf-16le'))
    return strings


def normalize_manifest(original):
    kind, header_size, size = struct.unpack_from('<HHI', original)
    assert kind == 3 and header_size == 8 and size == len(original)
    cursor = header_size
    chunks, strings, ids = [], [], []
    map_index = -1
    features = 0
    while cursor < size:
        kind, node_header, node_size = struct.unpack_from('<HHI', original, cursor)
        assert node_size >= node_header >= 8 and cursor + node_size <= size
        chunk = bytearray(original[cursor:cursor + node_size])
        if kind == 1:
            strings = strings_from_pool(chunk)
        elif kind == 0x0180:
            map_index = len(chunks)
            ids = list(struct.unpack_from(f'<{(node_size - node_header) // 4}I', chunk, node_header))
        elif kind == 0x0102:
            _, name, offset, stride, count, _, _, _ = struct.unpack_from('<II6H', chunk, node_header)
            if strings[name] == 'uses-feature':
                attrs = {}
                for i in range(count):
                    pos = node_header + offset + i * stride
                    _, key, _, _, _, value_type, value = struct.unpack_from('<IIIHBBI', chunk, pos)
                    attrs[strings[key]] = (pos, key, value_type, value)
                name_attr = attrs.get('name')
                if name_attr and name_attr[2] == 3 and strings[name_attr[3]] in (
                    'android.hardware.vulkan.level', 'android.hardware.vulkan.version'
                ):
                    for key, resource_id, value_type in [('required', REQUIRED, 0x12), ('version', VERSION, 0x10)]:
                        pos, index, old_type, data = attrs[key]
                        assert old_type == 3
                        value = strings[data]
                        typed = (0 if value == 'false' else NO_INDEX) if key == 'required' else int(value, 0)
                        if key == 'required':
                            assert value in {'false', 'true'}
                        ids.extend([0] * max(0, index - len(ids) + 1))
                        assert ids[index] in (0, resource_id)
                        ids[index] = resource_id
                        struct.pack_into('<IHBBI', chunk, pos + 8, NO_INDEX, 8, 0, value_type, typed)
                    features += 1
        chunks.append(chunk)
        cursor += node_size
    assert map_index >= 0 and features == 2
    chunks[map_index] = struct.pack(f'<HHI{len(ids)}I', 0x0180, 8, 8 + 4 * len(ids), *ids)
    body = b''.join(chunks)
    return struct.pack('<HHI', 3, 8, 8 + len(body)) + body


root = Path('.godot/apk-work')
exported = Path(sys.argv[1]) if len(sys.argv) > 1 else Path('dist/KarachunHospital3D-1.0.1-test-arm64.apk')
output = Path(sys.argv[2]) if len(sys.argv) > 2 else root / 'normalized-unaligned.apk'
template_apk = Path(sys.argv[3]) if len(sys.argv) > 3 else root / 'android_debug.apk'
with zipfile.ZipFile(exported) as original, zipfile.ZipFile(template_apk) as template:
    with zipfile.ZipFile(output, 'w') as result:
        for entry in original.infolist():
            content = original.read(entry)
            if entry.filename == 'AndroidManifest.xml':
                content = normalize_manifest(content)
            result.writestr(entry, content)
        if THEMED_ICON not in original.namelist():
            result.writestr(template.getinfo(THEMED_ICON), template.read(THEMED_ICON))
