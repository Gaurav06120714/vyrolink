"""Writes app/assets/licenses/third_party.json: every Rust crate the app ships
(normal dependencies of vl-ffi and vl-wasm) grouped by licence, with the
licence text taken from the crates' own files, plus jsQR for the web chat.
The app shows them in Settings -> About -> Open-source licences.

Run after changing Rust dependencies: python3 tools/gen-licenses.py
"""
import json
import pathlib
import re
import subprocess

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "app/assets/licenses/third_party.json"
ROOTS = {"vl-ffi", "vl-wasm"}

meta = json.loads(subprocess.check_output(
    ["cargo", "metadata", "--format-version", "1", "--locked"], cwd=ROOT / "core"))
pkgs = {p["id"]: p for p in meta["packages"]}
members = set(meta["workspace_members"])
nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}

# Everything reachable from the shipped crates through normal (not dev/build) edges.
seen, stack = set(), [i for i, p in pkgs.items() if p["name"] in ROOTS]
while stack:
    i = stack.pop()
    if i in seen:
        continue
    seen.add(i)
    for d in nodes[i]["deps"]:
        if any(k["kind"] is None for k in d["dep_kinds"]):
            stack.append(d["pkg"])
shipped = sorted((pkgs[i] for i in seen if i not in members), key=lambda p: p["name"])

FILES = {
    "MIT": ["LICENSE-MIT", "LICENSE-MIT.md", "LICENSE-MIT.txt"],
    "Apache-2.0": ["LICENSE-APACHE", "LICENSE-APACHE.md", "LICENSE-APACHE.txt", "LICENSE-APACHE-2.0"],
}
GENERIC = ["LICENSE", "LICENSE.md", "LICENSE.txt", "COPYING", "LICENCE"]


def ids(expr):
    return {t for t in re.split(r"[\s()/]+|\bOR\b|\bAND\b|\bWITH\b", expr or "") if t and t not in {"OR", "AND", "WITH"}}


def text_for(lic):
    """A licence text from a crate that uses it (its specific file, or a generic
    LICENSE file in a crate licensed under that id alone)."""
    for p in shipped:
        if lic not in ids(p.get("license")):
            continue
        d = pathlib.Path(p["manifest_path"]).parent
        names = FILES.get(lic, []) + (GENERIC if p.get("license", "").strip() == lic else [])
        for n in names:
            f = d / n
            if f.is_file():
                return f.read_text(errors="replace").strip()
    return None


# For "A OR B" the app uses the first permissive choice; "A AND B" needs both.
PREFER = ["MIT", "Apache-2.0", "BSD-3-Clause", "BSD-2-Clause", "BSD-1-Clause", "ISC", "Zlib", "Unicode-3.0", "Unlicense", "MPL-2.0"]


def chosen(expr):
    expr = (expr or "").replace("/", " OR ")
    out = set()
    for part in re.split(r"\bAND\b", expr):
        alts = [a for a in re.split(r"\bOR\b", part)]
        names = [t for a in alts for t in ids(a)]
        pick = next((x for x in PREFER if x in names), None)
        out |= {pick} if pick else ids(part)
    return out


groups = {}
for p in shipped:
    for lic in chosen(p.get("license")) or {"See the crate's documentation"}:
        groups.setdefault(lic, []).append(f'{p["name"]} {p["version"]}')
# jsQR 1.4.0 (web chat QR scanning) is Apache-2.0.
groups.setdefault("Apache-2.0", []).append("jsQR 1.4.0 (web chat)")

entries = []
for lic, names in sorted(groups.items()):
    body = text_for(lic)
    header = f"Licence: {lic}" + ("" if body else " (full text: https://spdx.org/licenses/" + lic + ".html)")
    entries.append({"packages": sorted(set(names)), "text": header + ("\n\n" + body if body else "")})

OUT.write_text(json.dumps({"entries": entries}, indent=1) + "\n")
print(f"{len(shipped)} crates, {len(entries)} licences -> {OUT.relative_to(ROOT)}")
for e in entries:
    print(f"  {e['text'].splitlines()[0]}: {len(e['packages'])} packages")
