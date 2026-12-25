"""给玩家机甲 humanoid_mecha.glb 绑定人形骨架（刚性权重）并导出带 skin 的 GLB。

用法（Blender 4.2 便携版，后台模式）：
    blender.exe --background --python tools/rig_mecha.py -- \
        assets/models/player/humanoid_mecha.glb \
        assets/models/player/humanoid_mecha_rigged.glb

说明：
- 源模型 36 个扁平 mesh、无骨骼无动画，且每个 mesh 横跨全身，不能按节点拆肢体；
  这里按顶点位置分区（Blender 世界坐标：x 左右 / y 前后 / z 高度）做**刚性蒙皮**——
  每个顶点 100% 绑一根骨骼，机械零件保持刚性不弯折，关节缝隙由零件间隙遮丑。
- 15 根骨骼：hips / spine / chest / head + 左右 upper_arm / forearm / hand / thigh / shin / foot。
- 分区阈值按源模型顶点分布实测：髋 0.80、肩 1.95、手臂 |x|>0.50 且 z>0.80、腿 z<0.80。
"""

import os
import sys

import bpy


def parse_args():
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    src = args[0] if len(args) > 0 else "assets/models/player/humanoid_mecha.glb"
    dst = args[1] if len(args) > 1 else "assets/models/player/humanoid_mecha_rigged.glb"
    return os.path.abspath(src), os.path.abspath(dst)


def build_armature():
    arm = bpy.data.armatures.new("MechaRig")
    arm_obj = bpy.data.objects.new("MechaRig", arm)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    arm_obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    def bone(name, head, tail, parent=None, connect=False):
        b = eb.new(name)
        b.head = head
        b.tail = tail
        if parent is not None:
            b.parent = eb[parent]
            b.use_connect = connect
        return b

    bone("hips", (0.0, 0.0, 0.80), (0.0, 0.0, 1.05))
    bone("spine", (0.0, 0.0, 1.05), (0.0, 0.0, 1.45), "hips", True)
    bone("chest", (0.0, 0.0, 1.45), (0.0, 0.0, 2.05), "spine", True)
    bone("head", (0.0, 0.0, 2.05), (0.0, 0.0, 2.45), "chest", True)
    for s, sx in (("L", 1.0), ("R", -1.0)):
        bone("upper_arm." + s, (sx * 0.50, 0.0, 1.95), (sx * 0.58, 0.0, 1.65), "chest")
        bone("forearm." + s, (sx * 0.58, 0.0, 1.65), (sx * 0.62, 0.0, 1.25), "upper_arm." + s, True)
        bone("hand." + s, (sx * 0.62, 0.0, 1.25), (sx * 0.64, 0.0, 0.90), "forearm." + s, True)
        bone("thigh." + s, (sx * 0.20, 0.0, 0.80), (sx * 0.20, 0.0, 0.42), "hips")
        bone("shin." + s, (sx * 0.20, 0.0, 0.42), (sx * 0.20, 0.0, 0.10), "thigh." + s, True)
        bone("foot." + s, (sx * 0.20, 0.0, 0.10), (sx * 0.20, 0.25, 0.04), "shin." + s, True)

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm_obj


def pick_bone(x, y, z):
    """按世界坐标把顶点分到骨骼：x 左右、z 高度（Blender 导入后 z 是竖直方向）。"""
    side = "L" if x >= 0.0 else "R"
    ax = abs(x)
    if ax > 0.50 and z > 0.80:
        if z >= 1.70:
            return "upper_arm." + side
        if z >= 1.25:
            return "forearm." + side
        return "hand." + side
    if z < 0.08:
        return "foot." + side
    if z < 0.42:
        return "shin." + side
    if z < 0.80:
        return "thigh." + side
    if z < 1.05:
        return "hips"
    if z < 1.45:
        return "spine"
    if z < 2.05:
        return "chest"
    return "head"


def main():
    src, dst = parse_args()
    print("RIG_SRC", src)
    print("RIG_DST", dst)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    print("RIG_MESHES", len(meshes))
    if not meshes:
        raise SystemExit("no mesh found in source glb")

    arm_obj = build_armature()

    counts = {}
    for o in meshes:
        mw = o.matrix_world
        groups = {}
        for v in o.data.vertices:
            x, y, z = mw @ v.co
            bn = pick_bone(x, y, z)
            groups.setdefault(bn, []).append(v.index)
            counts[bn] = counts.get(bn, 0) + 1
        for bn, idxs in groups.items():
            vg = o.vertex_groups.get(bn) or o.vertex_groups.new(name=bn)
            vg.add(idxs, 1.0, "REPLACE")
        mod = o.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj
        o.parent = arm_obj
    print("RIG_WEIGHTS", counts)

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.export_scene.gltf(
        filepath=dst,
        export_format="GLB",
        use_selection=True,
        export_skins=True,
        export_animations=False,
        export_apply=False,
    )
    print("RIG_EXPORTED", dst)


main()
