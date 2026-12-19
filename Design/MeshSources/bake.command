#!/bin/zsh
# Bake offline procedural masters. Keep editable metadata from each profile.
set -euo pipefail
cd -- "${0:A:h}/../.."
q="$(mktemp -d "${TMPDIR:-/tmp}/kumo-mesh.XXXXXXXX")"
trap 'rm -rf -- "$q"' EXIT
root=Sources/Kumo
swiftc -O "$root/UI/Layout/Geometry.swift" "$root/Catalog/MeshData.swift" Design/MeshSources/{MouseModel,G304Model,main}.swift -o "$q/bake"
"$q/bake" "$q"
python3 - "$q" <<'PY'
import json, sys, pathlib, shutil
work = pathlib.Path(sys.argv[1])
models = pathlib.Path('Sources/Kumo/Mice')
for key in ('g502','g304'):
    path = models / (key + '.kumo.json')
    profile = json.loads(path.read_text())
    assert profile['id'] == key
    profile.pop('model',None)
    header = json.dumps(profile,ensure_ascii=False,indent=2)
    mesh = (work / (key+'.mesh.json')).read_text()
    path.write_text(header[:-2] + ',\n  "model": {"mesh": ' + mesh + '}\n}\n')
shutil.copyfile(work/'generic.mesh.json',models/'generic.mesh.json')
PY
