"""Keycap icon, refined (round 4). Drawn on the macOS 1024 grid, scaled exactly (s = size / 1024).
Sizes up to 48 use a simplified drawing: a larger key, no legend, no dish, a bigger LED."""

WAYS = {
    "Signal": dict(base=["#F9F8F5", "#DCDAD4"], baseLine="#FFFFFF", skirt=["#EE551C", "#B0370A"],
                   face=["#FF9160", "#FF5F24"], rim="#FFD2B8", legend="#FFF5EE", ledOff="#A1380F", ledOn="#FFF8E2",
                   glow="#FFE6A0", cast="#4A1A0670"),
    "Graphite": dict(base=["#3C3C40", "#1A1A1D"], baseLine="#5E5E63", skirt=["#2B2B2E", "#0D0D0F"],
                     face=["#5B5B60", "#38383C"], rim="#8A8A90", legend="#F0F0F2", ledOff="#232325", ledOn="#FF6A2B",
                     glow="#FF6A2BCC", cast="#000000A0"),
}

def r(v, s): return round(v * s, 2)

def icon(way="Signal", state="Idle", size=512, name=None, animated=False, legend="eva", bare=False):
    c, s = WAYS[way], size / 1024
    small = size <= 48
    lit = state == "Listening"
    if small:
        sk, fa, led = (172, 160, 680, 690, 150), (212, 180, 600, 580, 124), (676, 220, 84)
    else:
        sk, fa, led = (222, 206, 580, 590, 128), (262, 226, 500, 480, 100), (682, 266, 40)
    kids = [
        {"name": "Body", "width": r(824, s), "height": r(824, s), "cornerRadius": r(185, s), "at": [r(100, s), r(100, s)],
         "fill": {"linear": c["base"], "angle": 90}, "stroke": c["baseLine"] + "AA", "strokeWidth": max(r(3, s), 0.5),
         "effects": [{"type": "drop-shadow", "x": 0, "y": r(12, s), "blur": r(28, s), "color": "#0000004D"}]},
        {"name": "Skirt", "width": r(sk[2], s), "height": r(sk[3], s), "cornerRadius": r(sk[4], s), "at": [r(sk[0], s), r(sk[1], s)],
         "fill": {"linear": c["skirt"], "angle": 90},
         "effects": [{"type": "drop-shadow", "x": 0, "y": r(44, s), "blur": r(70, s), "color": c["cast"]},
                     {"type": "drop-shadow", "x": 0, "y": r(8, s), "blur": r(10, s), "color": "#00000038"}]},
        {"name": "Face", "width": r(fa[2], s), "height": r(fa[3], s), "cornerRadius": r(fa[4], s), "at": [r(fa[0], s), r(fa[1], s)],
         "fill": {"linear": c["face"], "angle": 90}, "stroke": c["rim"] + "66", "strokeWidth": max(r(4, s), 0.5)},
    ]
    if bare:
        kids = kids[1:]
    if not small:
        kids.append({"name": "Dish", "type": "ellipse", "width": r(440, s), "height": r(330, s), "at": [r(292, s), r(244, s)],
                     "fill": {"radial": ["#FFFFFF30", "#FFFFFF00"]}})
    kids.append({"name": "LED", "type": "ellipse", "width": r(led[2], s), "height": r(led[2], s), "at": [r(led[0], s), r(led[1], s)],
                 "fill": c["ledOff"], "stroke": "#00000022", "strokeWidth": max(r(2, s), 0.3)})
    if lit or animated:
        kids.append({"name": "LED lit", "type": "ellipse", "width": r(led[2], s), "height": r(led[2], s), "at": [r(led[0], s), r(led[1], s)],
                     "fill": c["ledOn"], "effects": [{"type": "drop-shadow", "x": 0, "y": 0, "blur": r(40, s), "color": c["glow"]}]})
    if size >= 96:
        kids.append({"name": "Legend", "text": legend, "font": f"Inter Tight {r(84, s)}/{r(84, s)} 600 -1%",
                     "color": c["legend"], "at": [r(306, s), r(262, s)]})
    return {"name": name or f"Icon {way} {state} {size}", "width": size, "height": size, "stack": kids}
