"""Eva instrument language: keys with LEDs, a dark display, printed legends, aluminium faceplates, a mic grille.
Every surface in Eva is built from these; Signal orange appears only as LED light and on the one primary key."""

SIGNAL, AMBER, GREEN = "#FF5F24", "#FFB547", "#43D17A"
INK, MUTE, FAINT = "#1D1D1F", "#77736B", "#A39E95"
ALU = ["#EFEDE8", "#DDDAD3"]          # faceplate
KEY_FACE, KEY_SKIRT = ["#FFFFFF", "#EFEDE8"], ["#D8D5CE", "#B7B2A9"]
PRI_FACE, PRI_SKIRT = ["#FF8D58", "#FF6229"], ["#EE561D", "#B2390B"]
DARK_FACE, DARK_SKIRT = ["#4A4A4E", "#323235"], ["#2A2A2D", "#111113"]
SANS, MONO = "Geist", "Geist Mono"

def txt(text, size=13, line=None, weight=400, color=INK, mono=False, **k):
    fam = MONO if mono else SANS
    n = {"text": text, "font": f"{fam} {size}/{line or round(size * 1.4)} {weight}", "color": color}
    n.update(k); return n

def legend(text, color=MUTE, size=10):
    """Printed legend: lowercase mono, as on a keycap or a device panel."""
    return txt(text.lower(), size, size + 3, 500, color, mono=True)

def led(on=False, color=SIGNAL, size=6):
    n = {"name": "LED", "type": "ellipse", "width": size, "height": size,
         "fill": color if on else "#B9B4AA", "stroke": "#00000026" if not on else color, "strokeWidth": 0.5}
    if on: n["effects"] = [{"type": "drop-shadow", "x": 0, "y": 0, "blur": size * 1.6, "color": color + "CC"}]
    return n

def key(label, w=72, h=46, pressed=False, lit=None, kind="plain", sub=None, name=None, icon=None, align="tl"):
    """A keycap. kind: plain (aluminium-white), primary (signal), dark (graphite).
    pressed: the face sits lower and the shadow tightens. lit: None (no LED), False (LED off), True (LED on)."""
    face, skirt = {"plain": (KEY_FACE, KEY_SKIRT), "primary": (PRI_FACE, PRI_SKIRT), "dark": (DARK_FACE, DARK_SKIRT)}[kind]
    if pressed and kind == "plain":
        face = ["#E4E1DA", "#ECE9E3"]   # sunken: light falls on the lower edge
    lcol = {"plain": INK, "primary": "#FFF6EF", "dark": "#F2F0EC"}[kind]
    drop = 2 if pressed else 0
    depth = 3 if pressed else 5
    shadow = ([{"type": "drop-shadow", "x": 0, "y": 1, "blur": 1, "color": "#00000033"}] if pressed else
              [{"type": "drop-shadow", "x": 0, "y": 2, "blur": 2, "color": "#00000030"},
               {"type": "drop-shadow", "x": 0, "y": 6, "blur": 10, "color": "#0000001F"}])
    kids = [
        {"name": "Skirt", "width": w, "height": h - drop, "cornerRadius": 8, "at": [0, drop],
         "fill": {"linear": skirt, "angle": 90}, "effects": shadow},
        {"name": "Face", "width": w - 4, "height": h - depth - 3 - drop + (0 if not pressed else 0), "cornerRadius": 6.5,
         "at": [2, 2 + drop], "fill": {"linear": face, "angle": 90}, "stroke": "#FFFFFF66" if kind != "dark" else "#FFFFFF14", "strokeWidth": 0.75},
    ]
    content = []
    if icon: content.append({"icon": icon, "size": 13, "color": lcol})
    if label:
        lg = legend(label, lcol, 10.5) if not sub else txt(label, 12, 15, 600, lcol)
        if pressed: lg["font"] = lg["font"].replace(" 500", " 600")
        content.append(lg)
    if sub: content.append(legend(sub, lcol if kind != "plain" else MUTE, 9.5))
    if content:
        if align == "center":
            kids.append({"column": content, "gap": 2, "align": "center", "at": [w / 2, 2 + drop + (h - depth - 5) / 2, "center"]})
        else:
            kids.append({"column": content, "gap": 2, "at": [9, 7 + drop]})
    if lit is not None:
        kids.append(dict(led(lit, SIGNAL if kind != "primary" else "#FFF4D6", 5), at=[w - 12, 9 + drop]))
    return {"name": name or f"Key {label or icon}", "stack": kids, "width": w, "height": h}

def keyrow(options, selected, w=72, h=40, name="Key group"):
    """A choice: a row of keys; the chosen one is pressed with its LED on."""
    return {"name": name, "row": [key(o, w, h, pressed=(o == selected), lit=(o == selected)) for o in options], "gap": 6}

def display(children, w="fill", pad=(10, 12), name="Display"):
    """The dark readout. Mono text, warm white; LEDs inside it carry state."""
    return {"name": name, "column": children, "width": w, "padding": list(pad), "gap": 4, "cornerRadius": 9,
            "fill": {"linear": ["#1B1B1D", "#111112"], "angle": 90}, "stroke": "#00000099", "strokeWidth": 1,
            "effects": [{"type": "drop-shadow", "x": 0, "y": 1, "blur": 0, "color": "#FFFFFFAA"}]}

def dtext(text, size=12, color="#EDEAE3", weight=400):
    return txt(text, size, size + 4, weight, color, mono=True)

def grille(w, h, name="Grille"):
    """Mic grille: the one texture. Eva is the part of the Mac that listens."""
    return {"name": name, "width": w, "height": h, "cornerRadius": 8,
            "fill": {"pattern": "dots", "size": 7, "weight": 2.6, "color": "#00000030"}}

def faceplate(children, w=340, pad=16, gap=14, name="Faceplate", **k):
    n = {"name": name, "column": children, "width": w, "padding": pad, "gap": gap, "cornerRadius": 16,
         "fill": {"linear": ALU, "angle": 90}, "stroke": "#0000001F",
         "effects": [{"type": "drop-shadow", "x": 0, "y": 1, "blur": 0, "color": "#FFFFFF"},
                     {"type": "drop-shadow", "x": 0, "y": 20, "blur": 50, "color": "#0000002E"}]}
    n.update(k); return n

def numbered(n, label, content, note=None):
    """A panel section: number and legend on the left rule, controls below."""
    head = {"row": [legend(f"{n:02d}", FAINT), legend(label, INK), {"space": "fill"}] + ([legend(note, FAINT)] if note else []),
            "gap": 8, "width": "fill", "align": "center"}
    return {"name": f"{n:02d} {label}", "column": [head, content], "gap": 8, "width": "fill"}

def meter(level=5, n=10, color=SIGNAL):
    """LED level meter: segments, not a waveform."""
    return {"name": "Meter", "row": [{"width": 3, "height": 10, "cornerRadius": 1,
                                       "fill": color if i < level else "#3A3A3D"} for i in range(n)], "gap": 2, "align": "center"}
