"""Bundle the exact Cargo dependency license texts alongside the executable."""
import json
from pathlib import Path
import shutil
import sys

metadata = json.load(sys.stdin)
destination = Path(sys.argv[1])
destination.mkdir(parents=True, exist_ok=True)
entries = []
by_id = {package["id"]: package for package in metadata["packages"]}
helper = next(package["id"] for package in metadata["packages"] if package["name"] == "dji-link-monitor")
graph = {node["id"]: node["dependencies"] for node in metadata["resolve"]["nodes"]}
visited = set()
pending = [helper]
while pending:
    package_id = pending.pop()
    if package_id in visited:
        continue
    visited.add(package_id)
    pending.extend(graph[package_id])

for package_id in sorted(visited):
    package = by_id[package_id]
    if package["source"] is None:
        continue
    name = f'{package["name"]}-{package["version"]}'
    root = Path(package["manifest_path"]).parent
    files = set()
    for pattern in ("LICENSE*", "LICENCE*", "COPYRIGHT*", "NOTICE*", "UNLICENSE*"):
        files.update(path for path in root.glob(pattern) if path.is_file())
    if package["license_file"]:
        files.add(root / package["license_file"])
    if not files:
        raise SystemExit(f"No license file found for {name}")
    target = destination / name
    target.mkdir(exist_ok=True)
    for file in sorted(files):
        shutil.copyfile(file, target / file.name)
    entries.append(f'{name}  {package["license"] or package["license_file"]}')
(destination / "index.txt").write_text("\n".join(entries) + "\n", encoding="utf-8")
