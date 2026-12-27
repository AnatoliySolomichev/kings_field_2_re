#!/usr/bin/env python3
"""A very small glTF 2.0 writer: triangle soup with textures and vertex colour.

Written because OBJ cannot carry the one thing this project needs most. The
game's lighting is per cell and per face — `cell[+9] & 0x3f` picks a class whose
matrices the GTE applies to each face normal — and once that is computed there
is nowhere to put it in an OBJ. Godot ignores the vertex-colour extension.

So: glTF, with

  * `COLOR_0` carrying the baked light, so the picture does not depend on any
    light placed in the scene;
  * `KHR_materials_unlit`, for the same reason — the shading is already in the
    colours and an engine light on top of it would be wrong twice;
  * `NEAREST` sampling, because these are sixteen-colour textures and smoothing
    them is what makes a PlayStation level look like a phone game.

Vertices are not shared. Faces are flat-shaded with a colour of their own, so
sharing them would mean averaging colours across a corner, which is exactly the
softening this is trying to avoid.
"""
import hashlib
import json
import os
import struct

NEAREST = 9728
FLOAT, UINT = 5126, 5125
ARRAY_BUFFER, ELEMENT_BUFFER = 34962, 34963


class Gltf:
    def __init__(self):
        self.buf = bytearray()
        self.views, self.accessors = [], []
        self.meshes, self.materials, self.textures = [], [], []
        self.images, self.samplers = [], [{"magFilter": NEAREST,
                                           "minFilter": NEAREST}]

    def _view(self, data, target):
        while len(self.buf) % 4:
            self.buf.append(0)
        off = len(self.buf)
        self.buf += data
        self.views.append({"buffer": 0, "byteOffset": off,
                           "byteLength": len(data), "target": target})
        return len(self.views) - 1

    def _acc(self, data, kind, comp, count, target, mn=None, mx=None):
        a = {"bufferView": self._view(data, target), "componentType": comp,
             "count": count, "type": kind}
        if mn is not None:
            a["min"], a["max"] = mn, mx
        self.accessors.append(a)
        return len(self.accessors) - 1

    def material(self, name, png, double=False, blend=False):
        """A textured material; `double` draws both sides of a face. The game
        draws one, by NCLIP over the order of its points (level3d.py
        emit_object)."""
        self.images.append({"uri": png})
        self.textures.append({"sampler": 0, "source": len(self.images) - 1})
        self.materials.append({
            "name": name,
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": len(self.textures) - 1},
                "metallicFactor": 0.0, "roughnessFactor": 1.0},
            "doubleSided": bool(double),
            "extensions": {"KHR_materials_unlit": {}}})
        # `blend` is a semi-transparent primitive: the texture's alpha says how
        # much of each texel covers what is behind it (level3d.page_texture).
        # Everything else is cut out at half, which is the PlayStation's own
        # rule for colour 0.
        self.materials[-1].update({"alphaMode": "BLEND"} if blend else
                                  {"alphaMode": "MASK", "alphaCutoff": 0.5})
        return len(self.materials) - 1

    def plain(self, name, rgba):
        """An untextured material -- for the collision overlay, which is not a
        surface anyone textured but a fact about where the game lets you walk."""
        self.materials.append({
            "name": name,
            "pbrMetallicRoughness": {"baseColorFactor": list(rgba),
                                     "metallicFactor": 0.0,
                                     "roughnessFactor": 1.0},
            "alphaMode": "BLEND", "doubleSided": True,
            "extensions": {"KHR_materials_unlit": {}}})
        return len(self.materials) - 1

    def primitive(self, pos, nrm, uv, col, fog=None, cell=None, lit=None, mates=None):
        """Each list is one entry per vertex, three vertices to a triangle.

        `fog`, when given, is each vertex's (near, far) of the depth cue the
        game fades it with, written as TEXCOORD_1 for godot/scroll.gd's shader;
        `cell` and `lit`, for the tiles, the (x, z) of the grid's cell each is
        of and its (lighting class, turn), as TEXCOORD_2 and 3, which Godot
        hands a shader as CUSTOM0 (godot/terrain.gd); for the effects, the
        corner of its quad a triangle lacks and which its own is
        (godot/effects.gd faced). `mates`, eight floats a vertex, are the other
        corners of its face and how the depth cue goes over it, TEXCOORD_4 to 7,
        a shader's CUSTOM1 and 2 (tools/level3d.py mates_of).
        """
        n = len(pos)
        xs = [p[0] for p in pos]
        ys = [p[1] for p in pos]
        zs = [p[2] for p in pos]
        pa = self._acc(struct.pack(f"<{n * 3}f", *[c for p in pos for c in p]),
                       "VEC3", FLOAT, n, ARRAY_BUFFER,
                       [min(xs), min(ys), min(zs)], [max(xs), max(ys), max(zs)])
        na = self._acc(struct.pack(f"<{n * 3}f", *[c for p in nrm for c in p]),
                       "VEC3", FLOAT, n, ARRAY_BUFFER)
        ta = self._acc(struct.pack(f"<{n * 2}f", *[c for p in uv for c in p]),
                       "VEC2", FLOAT, n, ARRAY_BUFFER)
        ca = self._acc(struct.pack(f"<{n * 4}f", *[c for p in col for c in p]),
                       "VEC4", FLOAT, n, ARRAY_BUFFER)
        ia = self._acc(struct.pack(f"<{n}I", *range(n)), "SCALAR", UINT, n,
                       ELEMENT_BUFFER)
        attrs = {"POSITION": pa, "NORMAL": na, "TEXCOORD_0": ta, "COLOR_0": ca}
        if fog:
            attrs["TEXCOORD_1"] = self._acc(
                struct.pack(f"<{n * 2}f", *[float(c) for p in fog for c in p]),
                "VEC2", FLOAT, n, ARRAY_BUFFER)
        for name, pairs in (("TEXCOORD_2", cell), ("TEXCOORD_3", lit)):
            if pairs:
                attrs[name] = self._acc(
                    struct.pack(f"<{n * 2}f", *[float(c) for p in pairs for c in p]),
                    "VEC2", FLOAT, n, ARRAY_BUFFER)
        for i in range(4 if mates else 0):
            attrs[f"TEXCOORD_{4 + i}"] = self._acc(
                struct.pack(f"<{n * 2}f", *[float(c) for p in mates for c in p[2 * i:2 * i + 2]]),
                "VEC2", FLOAT, n, ARRAY_BUFFER)
        return {"attributes": attrs, "indices": ia}

    def write(self, path, prims, name="level", node=None):
        """`node` may differ from the mesh name: Godot reads import hints off
        the node, and a name ending in `-col` is what gives the level a
        collision body without a line of scene setup."""
        self.meshes.append({"name": name, "primitives": prims})
        return self._dump(path, [{"mesh": len(self.meshes) - 1,
                                  "name": node or name}])

    def write_nodes(self, path, items):
        """Many nodes, each with its own mesh and its own place.

        `items` is [(name, primitives, translation, rotation)], the rotation a
        quaternion (x, y, z, w). Godot imports each as a child it can find by
        name, which is what lets a script show and hide creatures one at a time.
        """
        nodes = []
        for name, prims, tr, rot in items:
            self.meshes.append({"name": name, "primitives": prims})
            nodes.append({"mesh": len(self.meshes) - 1, "name": name,
                          "translation": list(tr), "rotation": list(rot)})
        return self._dump(path, nodes)

    def _dump(self, path, nodes):
        """With no nodes, one empty node: levels 25 and 27 are open ground --
        not a wall, not an object -- and the world scene instances their
        overlays all the same. glTF wants no empty array and no buffer of no
        bytes, so those are left out."""
        base = os.path.basename(path).rsplit(".", 1)[0] + ".bin"
        if not nodes:
            nodes = [{"name": os.path.basename(path).rsplit(".", 1)[0]}]
        # The buffer's hash in the document itself. Godot decides whether to
        # import a scene again by the md5 of the .gltf alone, never of the
        # .bin beside it, so a rebuild that changed only vertex data -- the
        # colours, the normals, a position -- left the old mesh in
        # `.godot/imported/` and the port showed it: level 0's objects were
        # last imported on 2026-11-16, through every relighting since.
        doc = {
            "asset": {"version": "2.0",
                      "generator": "kings_field_2 tools/gltf.py",
                      "extras": {"bin_md5": hashlib.md5(bytes(self.buf)).hexdigest()}},
            "extensionsUsed": ["KHR_materials_unlit"],
            "scene": 0,
            "scenes": [{"nodes": list(range(len(nodes)))}],
            "nodes": nodes,
            "meshes": self.meshes,
            "materials": self.materials,
            "textures": self.textures,
            "images": self.images,
            "samplers": self.samplers,
            "accessors": self.accessors,
            "bufferViews": self.views,
            "buffers": [{"uri": base, "byteLength": len(self.buf)}] if self.buf else [],
        }
        doc = {k: v for k, v in doc.items() if v != []}
        if not self.materials:
            doc.pop("extensionsUsed")
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "w") as f:
            json.dump(doc, f, separators=(",", ":"))
        if self.buf:
            with open(os.path.join(os.path.dirname(path), base), "wb") as f:
                f.write(self.buf)
        return path, len(self.buf)
