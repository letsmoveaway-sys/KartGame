"""Mesh-building helpers for the kart asset scripts (run inside Blender).
Everything is built with bmesh/data API (no bpy.ops), so it is safe to run from a script or the MCP bridge.
Convention: X forward, +Y left, Z up, metres. glTF export turns this into Godot's X forward, Y up, Z right.
"""
import bpy, bmesh, math
from mathutils import Vector, Matrix



def scene():
    # Build in the current scene, inside our own collections (KA_*). A separate scene crashed Blender 5.3 on
    # depsgraph evaluation, so we no longer create one. Nothing outside the KA_* collections is touched.
    return bpy.context.scene


def coll(name):
    name = "KA_" + name
    c = bpy.data.collections.get(name)
    if not c:
        c = bpy.data.collections.new(name)
        scene().collection.children.link(c)
    return c


def clear_coll(name):
    """Remove the objects inside one of OUR collections (KA_*), never anything else."""
    c = bpy.data.collections.get("KA_" + name)
    if not c:
        return coll(name)
    for o in list(c.objects):
        d = o.data
        bpy.data.objects.remove(o, do_unlink=True)
        if d is not None and d.users == 0:
            if isinstance(d, bpy.types.Mesh):
                bpy.data.meshes.remove(d)
    return c


def mat(name, col, metal=0.0, rough=0.5, emit=None, emit_strength=3.0, coat=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*col, 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if coat:
        b.inputs["Coat Weight"].default_value = coat
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1.0)
        b.inputs["Emission Strength"].default_value = emit_strength
    m.diffuse_color = (*col, 1.0)
    m.roughness = rough
    m.metallic = metal
    return m


def new_obj(name, me, c, m=None):
    o = bpy.data.objects.new(name, me)
    c.objects.link(o)
    if m is not None:
        o.data.materials.append(m)
    return o


def smooth(o, angle=40):
    for p in o.data.polygons:
        p.use_smooth = True
    try:
        o.data.set_sharp_from_angle(angle=math.radians(angle))
    except Exception:
        pass
    return o


def flat(o):
    for p in o.data.polygons:
        p.use_smooth = False
    return o


def evaluated_mesh(o):
    # Evaluate in OUR scene's depsgraph (the active window scene may be a different one that lacks the object).
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    return bpy.data.meshes.new_from_object(o.evaluated_get(dg))


def to_mesh(o):
    """Curve/text object -> mesh object with the same name, place and collections."""
    me = evaluated_mesh(o)      # also refreshes matrix_world after a location/rotation change
    name, cs, mw = o.name, list(o.users_collection), o.matrix_world.copy()
    data = o.data
    bpy.data.objects.remove(o, do_unlink=True)
    if isinstance(data, bpy.types.Curve) and data.users == 0:
        bpy.data.curves.remove(data)
    n = bpy.data.objects.new(name, me)
    for c in cs:
        c.objects.link(n)
    n.matrix_world = mw
    return n


def apply_mods(o):
    me = evaluated_mesh(o)
    old = o.data
    o.modifiers.clear()
    o.data = me
    if old.users == 0:
        bpy.data.meshes.remove(old)
    return o


def tube(name, pts, r, m, c, res=8, radii=None, smooth_path=True, bevel_res=3):
    """Round tube along points. radii: optional per-point radius multipliers."""
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '3D'
    cu.bevel_depth = r
    cu.bevel_resolution = bevel_res
    cu.resolution_u = res
    cu.use_fill_caps = True
    if smooth_path and len(pts) >= 3:
        sp = cu.splines.new('BEZIER')
        sp.bezier_points.add(len(pts) - 1)
        for i, p in enumerate(pts):
            bp = sp.bezier_points[i]
            bp.co = p
            bp.handle_left_type = bp.handle_right_type = 'AUTO'
            if radii:
                bp.radius = radii[i]
    else:
        sp = cu.splines.new('POLY')
        sp.points.add(len(pts) - 1)
        for i, p in enumerate(pts):
            sp.points[i].co = (*p, 1)
            if radii:
                sp.points[i].radius = radii[i]
    o = bpy.data.objects.new(name, cu)
    c.objects.link(o)
    o.data.materials.append(m)
    n = to_mesh(o)
    smooth(n, 70)
    return n


def shaped_box(name, size, loc, m, c, fn=None, sub=(1, 1, 1), bevel=0.0, segs=2, subsurf=0, rot=(0, 0, 0)):
    """Box of `size` centred at `loc`. fn(u) gets/returns a Vector in normalised coords (-0.5..0.5) before scaling,
    so it can taper or bend the box. sub = cuts per axis (more cuts = smoother deformation)."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for axis, cuts in enumerate(sub):
        if cuts > 1:
            edges = [e for e in bm.edges if abs((e.verts[0].co - e.verts[1].co)[axis]) > 0.5]
            bmesh.ops.subdivide_edges(bm, edges=edges, cuts=cuts - 1, use_grid_fill=True)
    for v in bm.verts:
        u = Vector(v.co)
        if fn:
            u = fn(u)
        v.co = Vector((u.x * size[0], u.y * size[1], u.z * size[2]))
    bm.to_mesh(me)
    bm.free()
    o = new_obj(name, me, c, m)
    o.location = loc
    o.rotation_euler = rot
    if bevel > 0:
        md = o.modifiers.new("bev", 'BEVEL')
        md.width = bevel
        md.segments = segs
        md.limit_method = 'ANGLE'
        md.angle_limit = math.radians(35)
    if subsurf:
        md = o.modifiers.new("sub", 'SUBSURF')
        md.levels = subsurf
        md.render_levels = subsurf
    if bevel > 0 or subsurf:
        apply_mods(o)
    smooth(o, 45)
    return o


def rbox(name, size, loc, m, c, bevel=0.01, segs=2, subsurf=0, rot=(0, 0, 0)):
    return shaped_box(name, size, loc, m, c, None, (1, 1, 1), bevel, segs, subsurf, rot)


def cyl(name, r, depth, loc, m, c, verts=24, axis='Y', r2=None, rot=None):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=verts, radius1=r,
                          radius2=(r if r2 is None else r2), depth=depth)
    if axis == 'Y':
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(-90), 3, 'X'))
    elif axis == 'X':
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, 'Y'))
    bm.to_mesh(me)
    bm.free()
    o = new_obj(name, me, c, m)
    o.location = loc
    if rot:
        o.rotation_euler = rot
    smooth(o, 35)
    return o


def ellipsoid(name, radii, loc, m, c, segs=24, rings=14, rot=(0, 0, 0), keep=None):
    """UV ellipsoid. keep(v) -> bool keeps only matching vertices' faces (to cut shells)."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2]))
    if keep:
        dels = [f for f in bm.faces if not all(keep(v.co) for v in f.verts)]
        bmesh.ops.delete(bm, geom=dels, context='FACES')
    bm.to_mesh(me)
    bm.free()
    o = new_obj(name, me, c, m)
    o.location = loc
    o.rotation_euler = rot
    smooth(o, 60)
    return o


def solidify(o, t, offset=-1.0):
    md = o.modifiers.new("sol", 'SOLIDIFY')
    md.thickness = t
    md.offset = offset
    md.use_even_offset = True
    apply_mods(o)
    smooth(o, 60)
    return o


def lathe(name, profile, mats, c, segs=32, axis='Y', mat_idx=None):
    """profile: list of (radius, axial) points revolved about the axis. mat_idx: material per profile segment."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        ring = []
        for (r, ax) in profile:
            if axis == 'Y':
                ring.append(bm.verts.new((r * math.cos(a), ax, r * math.sin(a))))
            else:
                ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), ax)))
        rings.append(ring)
    for i in range(segs):
        r0, r1 = rings[i], rings[(i + 1) % segs]
        for j in range(len(profile) - 1):
            try:
                f = bm.faces.new((r0[j], r0[j + 1], r1[j + 1], r1[j]))
            except ValueError:
                continue
            if mat_idx:
                f.material_index = mat_idx[j]
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    o = new_obj(name, me, c)
    for mm in (mats if isinstance(mats, (list, tuple)) else [mats]):
        o.data.materials.append(mm)
    smooth(o, 50)
    return o


def join(objs, name):
    """Merge meshes into one object (no operators). The first object's transform becomes the result's."""
    objs = [o for o in objs if o is not None]
    bpy.context.view_layer.update()   # matrix_world is stale until the view layer updates after setting location
    target = objs[0]
    inv = target.matrix_world.inverted()
    bm = bmesh.new()
    mats = []
    for o in objs:
        local = [s.material for s in o.material_slots]
        remap = []
        for mm in local:
            if mm not in mats:
                mats.append(mm)
            remap.append(mats.index(mm))
        tmp = o.data.copy()
        tmp.transform(inv @ o.matrix_world)
        if o.matrix_world.determinant() < 0:
            tmp.flip_normals()
        for p in tmp.polygons:
            p.material_index = remap[p.material_index] if remap and p.material_index < len(remap) else 0
        bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for mm in mats:
        me.materials.append(mm)
    cs, mw = list(target.users_collection), target.matrix_world.copy()
    for o in objs:
        d = o.data
        bpy.data.objects.remove(o, do_unlink=True)
        if d is not None and d.users == 0:
            bpy.data.meshes.remove(d)
    n = bpy.data.objects.new(name, me)
    for c in cs:
        c.objects.link(n)
    n.matrix_world = mw
    return n


def mirror_y(o, name):
    """Copy of `o` mirrored across the XZ plane (left <-> right), as a real mesh."""
    me = o.data.copy()
    me.transform(Matrix.Translation(o.location) @ o.rotation_euler.to_matrix().to_4x4() @ Matrix.Diagonal((*o.scale, 1)))
    me.transform(Matrix.Scale(-1, 4, (0, 1, 0)))
    me.flip_normals()
    n = bpy.data.objects.new(name, me)
    for c in o.users_collection:
        c.objects.link(n)
    return n


def text_mesh(name, txt, size, loc, rot, m, c, extrude=0.002, align='CENTER', bold=True):
    cu = bpy.data.curves.new(name, 'FONT')
    cu.body = txt
    cu.size = size
    cu.extrude = extrude
    cu.align_x = align
    cu.align_y = 'CENTER'
    cu.offset_y = 0
    o = bpy.data.objects.new(name, cu)
    c.objects.link(o)
    o.location = loc
    o.rotation_euler = rot
    o.data.materials.append(m)
    n = to_mesh(o)
    flat(n)
    return n


def set_origin(o, world_point):
    """Move the object's origin to world_point without moving the geometry."""
    bpy.context.view_layer.update()
    wp = Vector(world_point)
    local = o.matrix_world.inverted() @ wp
    o.data.transform(Matrix.Translation(-local))
    o.matrix_world = o.matrix_world @ Matrix.Translation(local)
    return o


def mat_vcol(name, rough=0.85):
    """Material whose base colour is the mesh's colour attribute (exported to glTF as COLOR_0)."""
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    b.inputs["Roughness"].default_value = rough
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    nt.links.new(ca.outputs["Color"], b.inputs["Base Color"])
    return m


def vcol(o, fn, name="Col"):
    """Paint a per-corner colour attribute: fn(world_co, normal, material_index) -> (r,g,b)."""
    bpy.context.view_layer.update()
    me = o.data
    if name in me.color_attributes:
        me.color_attributes.remove(me.color_attributes[name])
    ca = me.color_attributes.new(name, 'BYTE_COLOR', 'CORNER')
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = me.color_attributes.find(name)
    mw = o.matrix_world
    for poly in me.polygons:
        nrm = (mw.to_3x3() @ poly.normal).normalized()
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            r, g, b = fn(mw @ v, nrm, poly.material_index)
            ca.data[li].color = (r, g, b, 1.0)
    return ca


def export_glb(objs, path, extra_kwargs=None):
    """Export exactly `objs` to a .glb. Uses the operator with an explicit selection in OUR scene."""
    # Never switch the window's scene: that redraws the viewport with ~40 new materials, and a Material Preview
    # or Rendered viewport then compiles shaders for minutes and freezes Blender (seen 2026-11-28).
    sc = scene()
    vl = bpy.context.view_layer
    prev_sel = [o for o in sc.objects if o.select_get(view_layer=vl)]
    for o in sc.objects:
        o.select_set(False, view_layer=vl)
    for o in objs:
        o.select_set(True, view_layer=vl)
    kw = dict(filepath=path, export_format='GLB', use_selection=True, export_apply=True, export_yup=True,
              export_texcoords=True, export_normals=True, export_materials='EXPORT', export_extras=False,
              export_cameras=False, export_lights=False)
    if extra_kwargs:
        kw.update(extra_kwargs)
    try:
        bpy.ops.export_scene.gltf(**kw)
    finally:
        for o in objs:
            o.select_set(False, view_layer=vl)
        for o in prev_sel:
            o.select_set(True, view_layer=vl)
    return path


# ------------------------------------------------------------------ swept shapes (bodywork)

def _catmull(pts, n):
    """Sample a smooth curve through pts (Catmull-Rom, open). Returns (points, tangents) as Vectors."""
    P = [Vector(p) for p in pts]
    P = [P[0] + (P[0] - P[1])] + P + [P[-1] + (P[-1] - P[-2])]
    segs = len(pts) - 1
    out, tan = [], []
    for k in range(n):
        u = k / (n - 1) * segs
        i = min(int(u), segs - 1)
        t = u - i
        p0, p1, p2, p3 = P[i], P[i + 1], P[i + 2], P[i + 3]
        t2, t3 = t * t, t * t * t
        pos = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
        d = 0.5 * ((-p0 + p2) + 2 * (2 * p0 - 5 * p1 + 4 * p2 - p3) * t + 3 * (-p0 + 3 * p1 - 3 * p2 + p3) * t2)
        out.append(pos)
        tan.append(d.normalized())
    return out, tan


def rrect(a0, a1, b0, b1, r, n=4, slope=0.0, step=0.02, vdiv=8):
    """Closed rounded-rectangle section (a = lateral, b = height), counter-clockwise.
    Straight edges are split every `step` metres so the surface can carry painted graphics.
    slope tilts the top: b_top(a) += slope * (a - centre)."""
    r = min(r, (a1 - a0) / 2 - 1e-4, (b1 - b0) / 2 - 1e-4)
    am = (a0 + a1) / 2
    corners = [((a1 - r, b0 + r), -90), ((a1 - r, b1 - r), 0), ((a0 + r, b1 - r), 90), ((a0 + r, b0 + r), 180)]
    arcs = []
    for (ca, cb), start in corners:
        arcs.append([(ca + r * math.cos(math.radians(start + 90 * k / n)), cb + r * math.sin(math.radians(start + 90 * k / n)))
                     for k in range(n + 1)])
    pts = []
    for i, arc in enumerate(arcs):
        pts.extend(arc)
        nxt = arcs[(i + 1) % 4][0]
        last = arc[-1]
        if i % 2 == 0:
            m = vdiv                                         # vertical edges: fixed count (height may vary)
        else:
            m = max(1, int(round((a1 - a0 - 2 * r) / step)))  # horizontal edges: width is constant along a sweep
        for k in range(1, m):
            f = k / m
            pts.append((last[0] + (nxt[0] - last[0]) * f, last[1] + (nxt[1] - last[1]) * f))
    out = []
    bmid = (b0 + b1) / 2
    for a, b in pts:
        if b > bmid:
            b += slope * (a - am) * ((b - bmid) / (b1 - bmid))
        out.append((a, b))
    return out


def loft(name, path, section_fn, m, c, samples=48, end_round=0.0):
    """Sweep a closed section along a horizontal path. section_fn(t) -> [(a, b)], a = offset along the path's
    right-hand horizontal normal (rotate tangent by -90 deg about Z), b = height. end_round (0..0.5): fraction
    of the length over which each end is rounded off (section shrinks on a quarter circle), then capped."""
    pos, tan = _catmull(path, samples)
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    for i, (p, t) in enumerate(zip(pos, tan)):
        tt = i / (samples - 1)
        sec = section_fn(tt)
        nrm = Vector((t.y, -t.x, 0.0)).normalized()
        k = 1.0
        if end_round > 0:
            s = min(tt, 1 - tt) / end_round
            if s < 1:
                k = math.sqrt(max(0.0, 1 - (1 - s) ** 2))
        ac = sum(a for a, b in sec) / len(sec)
        b0 = min(b for a, b in sec)
        ring = []
        for a, b in sec:
            aa = ac + (a - ac) * (0.25 + 0.75 * k)
            bb = b0 + (b - b0) * (0.40 + 0.60 * k)
            ring.append(bm.verts.new((p.x + nrm.x * aa, p.y + nrm.y * aa, p.z + bb)))
        rings.append(ring)
    nsec = len(rings[0])
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(nsec):
            bm.faces.new((r0[j], r0[(j + 1) % nsec], r1[(j + 1) % nsec], r1[j]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    o = new_obj(name, me, c, m)
    smooth(o, 60)
    return o


def mat_livery(name, rough=0.42, coat=0.35):
    """Satin plastic whose colour comes from the mesh's colour attribute (vertex-painted livery)."""
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = mat_vcol(name, rough)
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Coat Weight"].default_value = coat
    return m


def paint(o, fn, name="Col"):
    """Vertex-paint per FACE: fn(face_centre_world, face_normal_world) -> (r,g,b) (linear). Every corner of a face
    gets the face's colour, so graphic edges stay crisp instead of smearing across the face."""
    bpy.context.view_layer.update()
    me = o.data
    if name in me.color_attributes:
        me.color_attributes.remove(me.color_attributes[name])
    ca = me.color_attributes.new(name, 'BYTE_COLOR', 'CORNER')
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = me.color_attributes.find(name)
    mw = o.matrix_world
    m3 = mw.to_3x3()
    for poly in me.polygons:
        col = fn(mw @ poly.center, (m3 @ poly.normal).normalized())
        for li in poly.loop_indices:
            ca.data[li].color = (col[0], col[1], col[2], 1.0)
    return ca
