"""Lower-detail copies of the kart for other cars on track (step A4): assets/kart_lod1.glb and kart_lod2.glb.
Run after build_kart.py (it needs the KA_Kart collection):
    exec(open(r"C:\\dev\\kartgame\\tools\\blender\\build_lods.py").read())
Each LOD keeps every node name (Wheel_*, SteeringWheel, Helmet, ...) so the game animates it the same way as the
full kart; only the triangle count drops. LOD1 is about 20% of the full mesh, LOD2 about 6%.
"""
import bpy, sys, os, importlib

ROOT = os.environ.get("KG_ROOT", r"C:\dev\kartgame")
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import kh_helpers as kh
importlib.reload(kh)

SRC = bpy.data.collections["KA_Kart"]
LOD = kh.clear_coll("KartLOD")
LODS = {1: 0.20, 2: 0.06}


def make_lod(level, ratio):
    originals = list(SRC.objects)
    for o in originals:
        o.name = "_src_" + o.name
    copies = []
    try:
        for o in originals:
            n = o.copy()
            n.name = o.name[len("_src_"):]
            if o.type == 'MESH':
                n.data = o.data.copy()
            LOD.objects.link(n)
            if n.type == 'MESH' and len(n.data.polygons) > 60:
                md = n.modifiers.new("dec", 'DECIMATE')
                md.decimate_type = 'COLLAPSE'
                md.ratio = ratio
                kh.apply_mods(n)
                n.data.validate(clean_customdata=False)
            copies.append(n)
        path = os.path.join(ROOT, "assets", "kart_lod%d.glb" % level)
        kh.export_glb(copies, path)
        tris = sum(len(p.vertices) - 2 for c in copies if c.type == 'MESH' for p in c.data.polygons)
        print("LOD%d: %d tris -> %s" % (level, tris, path))
    finally:
        for c in copies:
            d = c.data
            bpy.data.objects.remove(c, do_unlink=True)
            if d is not None and isinstance(d, bpy.types.Mesh) and d.users == 0:
                bpy.data.meshes.remove(d)
        for o in originals:
            o.name = o.name[len("_src_"):]


for lv, r in LODS.items():
    make_lod(lv, r)
print("LODS OK")
