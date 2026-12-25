import os, re, collections

root = r"E:\工作\开发项目\PockCam\PockCam"
files = []
for dp, dn, fn in os.walk(root):
    for f in fn:
        if f.endswith(".swift"):
            files.append(os.path.join(dp, f))

decls = collections.defaultdict(list)
contents = {}
for p in files:
    txt = open(p, encoding="utf-8").read()
    contents[p] = txt
    for m in re.finditer(r"\b(?:struct|class|enum|actor)\s+([A-Za-z_][A-Za-z0-9_]*)", txt):
        name = m.group(1)
        line = txt[:m.start()].count("\n") + 1
        # skip nested private extensions? record all
        decls[name].append((os.path.basename(p), line))

print("Swift files:", len(files))
print("\n--- Potential duplicate top-level or same-name types ---")
for k, v in sorted(decls.items()):
    if len(v) > 1:
        print(k, v)

print("\n--- UIColor(hex:) outside CameraModel3DView ---")
for p, txt in contents.items():
    if "UIColor(hex:" in txt and not p.endswith("CameraModel3DView.swift"):
        for i, ln in enumerate(txt.splitlines(), 1):
            if "UIColor(hex:" in ln:
                print(os.path.basename(p), i, ln.strip())

print("\n--- Custom init signatures vs call sites for key views ---")
key_views = ["KnurledTopDial", "VerticalKnurledWheel", "RaisedCircleButton", "ZoomSquareButton", "FlashSwitchView", "HexBadgeView", "HistogramView", "BodySurface", "MetalPreviewView", "ViewfinderGestureLayer", "CrosshairReticle", "ChromeSphereButton", "CurrentStyleChip", "ShutterButtonView", "MicroPill", "ViewfinderGridOverlay"]
for kv in key_views:
    defs = []
    calls = []
    for p, txt in contents.items():
        m = re.search(r"struct\s+" + kv + r"\b[^\{]*\{(.*?)\n\}", txt, re.S)
        if m:
            body = m.group(1)
            fields = re.findall(r"^\s*var\s+(\w+)\s*:\s*([^\n=]+)", body, re.M)
            defs.append((os.path.basename(p), fields[:20]))
        for cm in re.finditer(r"\b" + kv + r"\s*\(([^)]{0,180})", txt):
            call_line = txt[:cm.start()].count("\n") + 1
            calls.append((os.path.basename(p), call_line, cm.group(1).replace("\n", " ")[:140]))
    print("\nTYPE", kv)
    for d in defs: print("  DEF", d)
    for c in calls[:12]: print("  CALL", c)
