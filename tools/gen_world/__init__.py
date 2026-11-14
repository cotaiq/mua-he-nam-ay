"""The 4 x 4 km outer-world bake, split out of tools/gen_world.py.

Run it with ``python tools/gen_world.py`` (that file keeps main()).
The modules mirror the original section banners: const (shared imports,
constants, log), noise, grids, lines (polylines), coast (World + core
load + coast + river), roads, lots, erosion, scatter, writer.
"""
from .const import *
from .noise import *
from .grids import *
from .lines import *
from .coast import *
from .roads import *
from .lots import *
from .erosion import *
from .scatter import *
from .writer import *
