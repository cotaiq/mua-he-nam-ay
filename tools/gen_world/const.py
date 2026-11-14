"""Shared imports, constants and the log() timer for the outer-world bake.

Split out of tools/gen_world.py: every package module does
``from .const import *`` so the old flat module namespace is reproduced
(numpy as np, math, os, sys, json, struct, time, ndimage,
RectBivariateSpline, cKDTree, all the constants and log()).
"""
import json
import math
import os
import struct
import sys
import time

import numpy as np
from scipy import ndimage
from scipy.interpolate import RectBivariateSpline
from scipy.spatial import cKDTree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "world")
CORE_DIR = os.path.join(ROOT, "assets", "mountains")
PREVIEW = os.path.join(os.path.dirname(ROOT), "artifacts", "world", "bake_preview.png")

CENTRE = (-8.0, -25.0)
X0, Z0 = -2056.0, -2073.0
CELL, CELLS = 256, 16
NW = CELL * CELLS + 1                  # 4097
CS = CELL + 1                           # 257 samples per cell side
SEA = 0.0
# core zone (the mountain grid): x0 -424, z0 -441, n 833
CX0, CZ0, CN = -424.0, -441.0, 833
CI = int(CX0 - X0)                      # 1632: core column offset
CJ = int(CZ0 - Z0)                      # 1632: core row offset
ROAD_GRADE = 0.10                       # profile limit (checked against 12%)
BATTER = 0.78                           # cut / fill batter, tan(38 deg)
TALUS = 0.78
HSCALE = 30.0                            # droplet erosion height unit (m)
ASPHALT_W, DIRT_W = 7.0, 4.0
# the railway (rail pass, 2026-09-29): one single-track loop round the core,
# 120 m out (outside the ring road), a 5 m formation (ballast shoulders) at
# no more than 1.5 %; roads cross it on the level.
RAIL_W = 5.0
RAIL_GRADE = 0.015
RAIL_OFFSET = 120.0
RAIL_CORNER = 210.0
TURN_R = 11.0                           # bus turnaround circles (centreline radius)

t_start = time.time()


def log(*a):
    print("[%6.1fs]" % (time.time() - t_start), *a, flush=True)

