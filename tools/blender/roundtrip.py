# Blender round trip check: import the Quaternius male, export it untouched.
import bpy
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\game\assets\thirdparty\quaternius\characters\Superhero_Male_FullBody.gltf")
for o in list(bpy.data.objects):
    if o.name == "Icosphere":
        bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=r"D:\game\artifacts\blender\roundtrip.glb", export_format="GLB", export_yup=True, export_apply=False, export_animations=False, export_skins=True)
print("EXPORTED")
