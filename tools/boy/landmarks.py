import numpy as np


def landmarks(p):
    """p: Nx3, feet at y=0, facing +z, T-pose. Returns heights / widths."""
    L = {}
    arm = p[np.abs(p[:, 0]) > 0.30]
    L["arm_y"] = float(np.median(arm[:, 1]))
    L["span"] = float(np.abs(p[:, 0]).max())
    # crotch: lowest point near x=0 that belongs to the torso (above leg gap)
    mid = p[np.abs(p[:, 0]) < 0.012]
    ys = np.sort(mid[:, 1])
    gaps = np.diff(ys)
    k = np.argmax(gaps * (ys[:-1] < 0.8))
    L["crotch"] = float(ys[k + 1])
    # top of head
    L["top"] = float(p[:, 1].max())
    # shoulder: where the body width (|x| extent excluding arms) jumps near arm height
    # chin/neck: narrowest width between arm_y and top
    best = (9, 0)
    for y in np.arange(L["arm_y"], L["arm_y"] + 0.25, 0.005):
        s = p[np.abs(p[:, 1] - y) < 0.004]
        if len(s) < 10:
            continue
        w = np.abs(s[:, 0]).max()
        if w < best[0]:
            best = (w, y)
    L["neck"] = float(best[1])
    L["neck_w"] = float(best[0])
    # armpit: below arm_y, first height where the body is narrow again
    for y in np.arange(L["arm_y"], L["arm_y"] - 0.2, -0.005):
        s = p[np.abs(p[:, 1] - y) < 0.004]
        if len(s) and np.abs(s[:, 0]).max() < 0.2:
            L["armpit"] = float(y)
            break
    # wrist: x where arm thickness is minimal beyond 0.25
    xs = np.arange(0.22, L["span"] - 0.05, 0.005)
    th = []
    for x in xs:
        s = p[np.abs(np.abs(p[:, 0]) - x) < 0.004]
        th.append(np.ptp(s[:, 1]) if len(s) > 3 else 9)
    L["wrist_x"] = float(xs[int(np.argmin(th))])
    # leg: knee guess = crotch * 0.5 ; ankle = narrowest leg below 0.2
    best = (9, 0)
    for y in np.arange(0.05, 0.2, 0.005):
        s = p[(np.abs(p[:, 1] - y) < 0.004) & (p[:, 0] > 0)]
        if len(s) < 5:
            continue
        w = np.ptp(s[:, 0]) + np.ptp(s[:, 2])
        if w < best[0]:
            best = (w, y)
    L["ankle"] = float(best[1])
    L["hip_w"] = float(np.abs(p[np.abs(p[:, 1] - (L["crotch"] + 0.04)) < 0.005][:, 0]).max())
    return L
