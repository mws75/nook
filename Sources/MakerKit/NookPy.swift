/// The helper file every Blender script starts from. It builds in Blender's axes and hands Nook the shape, grouped by material, in Nook's.
enum NookPy {
  static let source = #"""
"""Helpers for building one furniture item for Nook in Blender. Metres, Z up, the item's front faces -Y, floor at z = 0, centred on x = 0, y = 0."""
import bpy, bmesh, json, math, os, struct, sys
from math import radians, sin, cos, pi
from mathutils import Vector, Matrix, Euler

_OUT = os.environ.get("NOOK_OUT", ".")
_LIMIT = int(os.environ.get("NOOK_TRIANGLES", "40000"))
_KINDS = {"paint": (0.55, 0), "fabric": (0.95, 0), "velvet": (1.0, 0), "leather": (0.5, 0), "wood": (0.6, 0), "metal": (0.3, 1), "glass": (0.05, 0), "ceramic": (0.2, 0),
          "stone": (0.7, 0), "plastic": (0.4, 0), "foliage": (0.7, 0), "carpet": (1.0, 0), "tile": (0.25, 0), "mirror": (0.02, 1), "glow": (0.5, 0), "paper": (0.9, 0)}

def _clear():
  for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)
  for block in (bpy.data.meshes, bpy.data.curves, bpy.data.materials, bpy.data.cameras, bpy.data.lights):
    for b in list(block): block.remove(b)
if not os.environ.get("NOOK_KEEP"): _clear()

def _lin(c): return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def material(name, color="#B9B2A8", kind="paint"):
  """A named surface. kind is one of paint, fabric, velvet, leather, wood, metal, glass, ceramic, stone, plastic, foliage, carpet, tile, mirror, glow, paper."""
  if kind not in _KINDS: raise ValueError(f"material kind {kind!r} is not one of {sorted(_KINDS)}")
  h = color.lstrip("#"); rgb = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
  m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
  m["kind"] = kind; m["color"] = "#" + h.upper()
  m.use_nodes = True
  b = m.node_tree.nodes.get("Principled BSDF")
  if b:
    b.inputs["Base Color"].default_value = (*[_lin(c) for c in rgb], 1)
    b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value = _KINDS[kind]
  m.diffuse_color = (*[_lin(c) for c in rgb], 1)
  return m

def _srgb(c): return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055

def _seen(m):
  """Color and kind of a material as it is now, so edits made by hand in Blender count."""
  if m is None: return "#B9B2A8", "paint"
  c = None; metal = 0.0
  try:
    b = m.node_tree.nodes.get("Principled BSDF") if m.node_tree else None
    if b is not None:
      if not b.inputs["Base Color"].is_linked: c = b.inputs["Base Color"].default_value[:3]
      metal = b.inputs["Metallic"].default_value
  except Exception: pass
  if c is None: c = m.diffuse_color[:3]
  color = "#" + "".join("%02X" % max(0, min(255, round(_srgb(max(0.0, x)) * 255))) for x in c)
  kind = m.get("kind"); was = m.get("color")
  if kind not in _KINDS: kind = "metal" if metal > 0.5 else "paint"
  if isinstance(was, str) and len(was) == 7 and all(abs(int(was[i:i + 2], 16) - int(color[i:i + 2], 16)) <= 2 for i in (1, 3, 5)): color = was
  return color, kind

def _link(o, mat=None):
  bpy.context.scene.collection.objects.link(o)
  if mat is not None and hasattr(o.data, "materials"): o.data.materials.append(mat)
  return o

def from_bmesh(name, bm, mat=None, at=(0, 0, 0)):
  """Turns a bmesh you built into an object."""
  me = bpy.data.meshes.new(name); bm.normal_update(); bm.to_mesh(me); bm.free()
  o = bpy.data.objects.new(name, me); o.location = at
  return _link(o, mat)

def box(name, size, at, mat, bevel=0.004, segments=3, turn=(0, 0, 0)):
  """Box of size (x, y, z) centred at `at`, with rounded edges. turn = degrees about x, y, z."""
  bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
  bmesh.ops.scale(bm, vec=size, verts=bm.verts)
  o = from_bmesh(name, bm, mat, at); o.rotation_euler = [radians(a) for a in turn]
  if bevel > 0: round_edges(o, min(bevel, min(size) * 0.45), segments)
  return o

def soft(name, size, at, mat, radius=0.04, puff=0.0, turn=(0, 0, 0), levels=2):
  """Padded block: cushion, mattress, upholstered panel. radius rounds the edges, puff swells the faces outward (metres)."""
  bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
  bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=6, use_grid_fill=True)
  h = Vector(size) / 2
  for v in bm.verts:
    p = Vector((v.co.x * 2, v.co.y * 2, v.co.z * 2))
    for i in range(3):
      j, k = (i + 1) % 3, (i + 2) % 3
      if abs(abs(p[i]) - 1) < 1e-5:
        swell = puff * (1 - p[j] ** 2) * (1 - p[k] ** 2)
        v.co[i] = math.copysign(0.5 + swell / max(size[i], 1e-6), p[i])
  bmesh.ops.scale(bm, vec=size, verts=bm.verts)
  o = from_bmesh(name, bm, mat, at); o.rotation_euler = [radians(a) for a in turn]
  round_edges(o, min(radius, min(size) * 0.45), 4)
  return o

def cylinder(name, radius, height, at, mat, top_radius=None, segments=40, turn=(0, 0, 0), bevel=0.002):
  """Upright cylinder or cone centred at `at`."""
  bm = bmesh.new()
  bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments, radius1=radius, radius2=radius if top_radius is None else top_radius, depth=height)
  o = from_bmesh(name, bm, mat, at); o.rotation_euler = [radians(a) for a in turn]
  if bevel > 0: round_edges(o, min(bevel, radius * 0.4, height * 0.4), 2)
  return o

def ball(name, size, at, mat, turn=(0, 0, 0)):
  """Ellipsoid of full size (x, y, z)."""
  bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=16, radius=0.5)
  bmesh.ops.scale(bm, vec=size, verts=bm.verts)
  o = from_bmesh(name, bm, mat, at); o.rotation_euler = [radians(a) for a in turn]
  return o

def lathe(name, profile, mat, at=(0, 0, 0), segments=48, smooth_profile=True, wall=0.0):
  """Turned shape from (radius, z) points, bottom to top. wall > 0 makes an open hollow shell of that thickness (vase, bowl, lampshade)."""
  pts = [(max(r, 0.0), z) for r, z in profile]
  if smooth_profile and len(pts) > 2:
    cu = bpy.data.curves.new(name + "_p", "CURVE"); cu.dimensions = "3D"; cu.resolution_u = 6
    s = cu.splines.new("NURBS"); s.points.add(len(pts) - 1); s.use_endpoint_u = True; s.order_u = 3
    for p, (r, z) in zip(s.points, pts): p.co = (r, 0, z, 1)
    t = bpy.data.objects.new(name + "_p", cu); me = bpy.data.meshes.new_from_object(t)
    pts = [(max(v.co.x, 0.0), v.co.z) for v in me.vertices]
    bpy.data.meshes.remove(me); bpy.data.objects.remove(t); bpy.data.curves.remove(cu)
  bm = bmesh.new(); vs = [bm.verts.new((r, 0, z)) for r, z in pts]
  for a, b in zip(vs, vs[1:]): bm.edges.new((a, b))
  bmesh.ops.spin(bm, geom=bm.verts[:] + bm.edges[:], cent=(0, 0, 0), axis=(0, 0, 1), angle=2 * pi, steps=segments, use_duplicate=False)
  bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
  if wall <= 0:
    ends = [e for e in bm.edges if e.is_boundary]
    if ends: bmesh.ops.holes_fill(bm, edges=ends)
  bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
  o = from_bmesh(name, bm, mat, at)
  if wall > 0:
    m = o.modifiers.new("wall", "SOLIDIFY"); m.thickness = wall; m.offset = -1
  return o

def tube(name, points, radius, mat, closed=False, smooth_path=True, resolution=8):
  """Round rod through 3D points: legs, rails, piping, wire, handles. radius may be one number or one per point."""
  cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 1.0 if isinstance(radius, (list, tuple)) else radius
  cu.bevel_resolution = resolution // 2; cu.use_fill_caps = True; cu.resolution_u = 8
  s = cu.splines.new("NURBS" if smooth_path and len(points) > 2 else "POLY"); s.points.add(len(points) - 1)
  for i, (p, q) in enumerate(zip(s.points, points)):
    p.co = (*q, 1); p.radius = radius[min(i, len(radius) - 1)] if isinstance(radius, (list, tuple)) else 1
  s.use_cyclic_u = closed
  if s.type == "NURBS": s.use_endpoint_u = not closed; s.order_u = 3
  return _link(bpy.data.objects.new(name, cu), mat)

def extrude(name, outline, depth, mat, at=(0, 0, 0), plane="front", bevel=0.004):
  """Flat cut-out from 2D points, thickened by depth and centred on `at` across the thickness. plane "front": points are (x, z); "side": (y, z); "top": (x, y)."""
  bm = bmesh.new(); vs = [bm.verts.new((a, 0, b) if plane == "front" else (0, a, b) if plane == "side" else (a, b, 0)) for a, b in outline]
  f = bm.faces.new(vs); n = Vector((0, 1, 0) if plane == "front" else (1, 0, 0) if plane == "side" else (0, 0, 1))
  r = bmesh.ops.extrude_face_region(bm, geom=[f]); bmesh.ops.translate(bm, vec=n * depth, verts=[g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)])
  bmesh.ops.translate(bm, vec=-n * depth / 2, verts=bm.verts); bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
  o = from_bmesh(name, bm, mat, at)
  if bevel > 0: round_edges(o, min(bevel, depth * 0.4), 2)
  return o

def round_edges(o, width=0.004, segments=3):
  """Bevels the sharp edges."""
  m = o.modifiers.new("round", "BEVEL"); m.width = width; m.segments = segments; m.limit_method = "ANGLE"; m.angle_limit = radians(35); m.harden_normals = False
  return o

def smooth(o, levels=2):
  """Subdivision surface: turns a coarse cage into a smooth organic form."""
  m = o.modifiers.new("smooth", "SUBSURF"); m.levels = levels; m.render_levels = levels
  return o

_origin = None
def mirror(o, axis="X"):
  """Adds the mirror image across the item's centre plane. axis "X" (left/right), "Y" (front/back) or "XY" (all four corners)."""
  global _origin
  if _origin is None or _origin.name not in bpy.data.objects:
    _origin = bpy.data.objects.new("nook_origin", None); bpy.context.scene.collection.objects.link(_origin)
  if o.type != "MESH": o = to_mesh(o)
  m = o.modifiers.new("mirror", "MIRROR"); m.use_axis = ("X" in axis, "Y" in axis, False); m.mirror_object = _origin; m.use_mirror_merge = False
  return o

def copies(o, count, step=(0, 0, 0), spin=0.0):
  """Returns count - 1 more linked copies, each moved by step and turned spin degrees about the vertical line through the centre."""
  out = []
  for i in range(1, count):
    c = o.copy(); bpy.context.scene.collection.objects.link(c)
    c.matrix_world = Matrix.Rotation(radians(spin * i), 4, "Z") @ Matrix.Translation(Vector(step) * i) @ o.matrix_world
    out.append(c)
  return out

def to_mesh(o):
  """Applies modifiers and curves, giving an editable mesh object."""
  dg = bpy.context.evaluated_depsgraph_get(); dg.update()
  me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), depsgraph=dg)
  n = bpy.data.objects.new(o.name, me); n.matrix_world = o.matrix_world.copy()
  for k in o.keys(): n[k] = o[k]
  bpy.context.scene.collection.objects.link(n); name = o.name; bpy.data.objects.remove(o, do_unlink=True); n.name = name
  return n

def rest(o):
  """Marks a part whose flat top can hold things: table top, shelf, seat."""
  o["rest"] = True; return o

def _gather():
  dg = bpy.context.evaluated_depsgraph_get(); dg.update(); out = []
  for o in bpy.context.scene.objects:
    if o.type not in {"MESH", "CURVE", "SURFACE", "FONT", "META"} or o.hide_render: continue
    e = o.evaluated_get(dg)
    try: me = bpy.data.meshes.new_from_object(e, depsgraph=dg)
    except RuntimeError: continue
    if len(me.polygons) == 0: bpy.data.meshes.remove(me); continue
    me.transform(o.matrix_world)
    if o.matrix_world.determinant() < 0: me.flip_normals()
    out.append((o, me))
  return out

def _frame(lo, hi):
  """Points every 3D view at the item, close enough to work on, so the file does not open on a speck."""
  centre = (lo + hi) / 2; reach = max((hi - lo).length, 0.05)
  try:
    for s in bpy.data.screens:
      for a in s.areas:
        if a.type != "VIEW_3D": continue
        for sp in a.spaces:
          if sp.type != "VIEW_3D": continue
          sp.clip_start = min(0.01, reach / 200); sp.clip_end = max(100.0, reach * 50)
          r = sp.region_3d
          if r is not None:
            r.view_perspective = "PERSP"; r.view_location = centre; r.view_distance = reach * 1.9
            r.view_rotation = Euler((radians(68), 0, radians(-32))).to_quaternion()
  except Exception: pass

def finish(sharp=40):
  """Call once at the end. Checks the model and hands it to Nook."""
  parts = _gather()
  if not parts: raise RuntimeError("finish(): the scene has no geometry")
  warnings = []; total = 0
  for o, me in parts:
    me.calc_loop_triangles(); total += len(me.loop_triangles)
  if total > _LIMIT:
    # Too heavy for a room full of furniture: thin every part by the same share.
    ratio = _LIMIT / total * 0.97; thin = []
    for o, me in parts:
      t = bpy.data.objects.new("thin", me); bpy.context.scene.collection.objects.link(t)
      m = t.modifiers.new("d", "DECIMATE"); m.ratio = ratio
      dg = bpy.context.evaluated_depsgraph_get(); dg.update()
      me2 = bpy.data.meshes.new_from_object(t.evaluated_get(dg), depsgraph=dg); bpy.data.objects.remove(t, do_unlink=True)
      thin.append((o, me2))
    parts = thin; warnings.append(f"{total} triangles was over the limit of {_LIMIT}; Nook thinned the model. Use fewer subdivision levels and segments.")
  lo = Vector((1e9,) * 3); hi = -lo; boxes = []; tops = []
  for o, me in parts:
    a = Vector((1e9,) * 3); b = -a
    for v in me.vertices:
      for i in range(3): a[i] = min(a[i], v.co[i]); b[i] = max(b[i], v.co[i])
    boxes.append((o.name, a, b))
    if o.get("rest"): tops.append((a, b))
    for i in range(3): lo[i] = min(lo[i], a[i]); hi[i] = max(hi[i], b[i])
  size = hi - lo
  keep = os.environ.get("NOOK_BLEND")
  if keep:
    # A copy for editing by hand, with every part and modifier still live.
    _frame(lo, hi)
    bpy.ops.wm.save_as_mainfile(filepath=keep, check_existing=False, copy=True)
  if max(size) > 12 or max(size) < 0.005: raise RuntimeError(f"finish(): the model is {size.x:.3f} x {size.y:.3f} x {size.z:.3f} m. Work in metres.")
  # Parts that touch nothing else are almost always mistakes.
  gap = 0.004
  for i, (n, a, b) in enumerate(boxes):
    if len(boxes) == 1 or a.z - lo.z < gap: continue
    near = min(max(max(a[k] - d[k], c[k] - b[k]) for k in range(3)) for j, (_, c, d) in enumerate(boxes) if j != i)
    if near > gap: warnings.append(f"{n} floats {near * 100:.1f} cm away from every other part")
  shift = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
  def nook(v): return (v.x - shift.x, v.z - shift.z, -(v.y - shift.y))
  groups = {}; tris = 0
  for o, me in parts:
    for p in me.polygons: p.use_smooth = True
    try: me.set_sharp_from_angle(angle=radians(sharp))
    except Exception: pass
    me.calc_loop_triangles(); normals = me.corner_normals; mats = me.materials
    for t in me.loop_triangles:
      m = mats[t.material_index] if t.material_index < len(mats) and mats[t.material_index] else None
      g = groups.setdefault(m.name if m else "body", {"mat": m, "index": {}, "p": [], "n": [], "i": []})
      for li, vi in zip(t.loops, t.vertices):
        nv = normals[li].vector; key = (id(me), vi, round(nv.x, 3), round(nv.y, 3), round(nv.z, 3))
        k = g["index"].get(key)
        if k is None:
          k = len(g["p"]) // 3; g["index"][key] = k
          g["p"] += nook(me.vertices[vi].co); g["n"] += (nv.x, nv.z, -nv.y)
        g["i"].append(k)
      tris += 1
  def six(a, b):
    p, q = nook(a), nook(b); return [min(p[0], q[0]), min(p[1], q[1]), min(p[2], q[2]), max(p[0], q[0]), max(p[1], q[1]), max(p[2], q[2])]
  head = {"size": [size.x, size.z, size.y], "groups": [], "boxes": [six(a, b) for _, a, b in boxes], "tops": [six(a, b) for a, b in tops]}
  body = b""
  for name, g in groups.items():
    color, kind = _seen(g["mat"])
    head["groups"].append({"material": name, "kind": kind, "color": color, "vertices": len(g["p"]) // 3, "triangles": len(g["i"]) // 3})
    body += struct.pack(f"<{len(g['p'])}f", *g["p"]) + struct.pack(f"<{len(g['n'])}f", *g["n"]) + struct.pack(f"<{len(g['i'])}I", *g["i"])
  if len(groups) > 12: warnings.append(f"{len(groups)} materials; keep to 8 or fewer by sharing materials between parts")
  h = json.dumps(head).encode()
  with open(os.path.join(_OUT, "model.nookmesh"), "wb") as f: f.write(b"NKM1" + struct.pack("<I", len(h)) + h + body)
  report = {"size_cm": [round(size.x * 100, 1), round(size.y * 100, 1), round(size.z * 100, 1)], "triangles": tris, "parts": len(parts), "materials": [g["material"] for g in head["groups"]], "warnings": warnings,
            "part_boxes_cm": {n: [round((a.x - shift.x) * 100, 1), round((a.y - shift.y) * 100, 1), round((a.z - shift.z) * 100, 1), round((b.x - shift.x) * 100, 1), round((b.y - shift.y) * 100, 1), round((b.z - shift.z) * 100, 1)] for n, a, b in boxes[:80]}}
  with open(os.path.join(_OUT, "report.json"), "w") as f: json.dump(report, f)
  for o, me in parts: bpy.data.meshes.remove(me)
  print("NOOK_DONE")
"""#
  /// Rebuilds an item made of simple parts as Blender objects, one for each material, from parts.json beside it.
  static let fromParts = #"""
from nook import *
d = json.load(open(os.path.join(os.environ["NOOK_OUT"], "parts.json")))
for g in d["groups"]:
  m = material(g["name"], g["color"], g["kind"])
  me = bpy.data.meshes.new(g["name"]); me.from_pydata([tuple(v) for v in g["p"]], [], [tuple(f) for f in g["i"]]); me.update()
  bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00002); bm.to_mesh(me); bm.free()
  o = bpy.data.objects.new(g["name"], me); bpy.context.scene.collection.objects.link(o); me.materials.append(m)
finish()
"""#
  /// Reads back a file the person edited by hand.
  static let fromBlend = "import nook\nnook.finish()\n"
}
