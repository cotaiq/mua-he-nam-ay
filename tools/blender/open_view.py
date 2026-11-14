# Opens boy.blend in front orthographic view, material preview, framed on the boy.
import bpy, math
from mathutils import Euler

def setup():
    for win in bpy.context.window_manager.windows:
        for area in win.screen.areas:
            if area.type == 'VIEW_3D':
                sp = area.spaces[0]
                sp.shading.type = 'MATERIAL'
                r3d = sp.region_3d
                r3d.view_perspective = 'ORTHO'
                r3d.view_rotation = Euler((math.pi / 2, 0, 0)).to_quaternion()
                r3d.view_location = (0.0, 0.0, 0.65)
                r3d.view_distance = 2.3
    return None

bpy.app.timers.register(setup, first_interval=2.0)
