#!/usr/bin/env python3
"""README art for github.com/uxfreak/eva: hero (light + dark), the scripted 'how it works' reel, and the
screens image built from real app renders (app-renders/, from `eva --render-ui`).
Run via scripts/make-readme-media.sh (renders app screens into design/app-renders first)."""
import json, os
from keycap import icon
from ui import *

HERE = os.path.dirname(os.path.abspath(__file__))
R = lambda name: os.path.join(HERE, "app-renders", name)

def readout_live(words, w=520, dark_bg=False):
    return {"name": "Hero readout", "column": [
        {"row": [led(True, SIGNAL, 7), txt("rec", 12, 16, 500, "#F2EFE8", mono=True), {"space": "fill"}, meter(7, 8),
                 txt("0:06", 11, 15, 400, "#8F8A80", mono=True)], "gap": 8, "align": "center", "width": "fill"},
        {"row": [txt(words[0], 15, 20, 400, "#8F8A80"), txt(words[1], 15, 20, 500, "#F4F1EA"),
                 {"width": 2, "height": 15, "fill": SIGNAL, "cornerRadius": 1,
                  "effects": [{"type": "drop-shadow", "x": 0, "y": 0, "blur": 6, "color": SIGNAL + "CC"}]}],
         "gap": 5, "align": "center"}],
        "width": w, "padding": [12, 22, 14, 22], "gap": 8, "fill": "#000000", "cornerRadius": {"bottom": 22}}

def hero(dark):
    bg = {"linear": ["#1C1C1F", "#0E0E10"], "angle": 90} if dark else {"linear": ["#F1EFEA", "#DCD9D2"], "angle": 90}
    ink = "#F2F0EC" if dark else INK
    sub = "#A39E95" if dark else "#5C5850"
    grille_col = "#FFFFFF14" if dark else "#00000024"
    return {"name": "Hero dark" if dark else "Hero light", "width": 1280, "height": 600, "fill": bg, "overflow": "hidden",
            "stack": [
        {"name": "Grille", "width": 1280, "height": 600, "fill": {"pattern": "dots", "size": 9, "weight": 2.4, "color": grille_col},
         "opacity": 0.55, "at": [0, 0]},
        {"name": "Notch", "width": 230, "height": 30, "fill": "#000000", "cornerRadius": {"bottom": 14}, "at": ["top center", 0, 0]},
        dict(readout_live(["so the review moves to", "thursday afternoon"]), at=["top center", 0, 0]),
        dict(icon("Graphite" if dark else "Signal", "Listening", 400, name="Hero key"), at=[120, 150]),
        {"name": "Words", "column": [
            {"row": [txt("eva", 132, 132, 600, ink, letterSpacing="-4%"),
                     {"type": "ellipse", "width": 30, "height": 30, "fill": SIGNAL, "alignSelf": "start", "margin": {"top": 34},
                      "effects": [{"type": "drop-shadow", "x": 0, "y": 0, "blur": 18, "color": SIGNAL + "99"}]}], "gap": 4},
            txt("hold fn. speak. let go.", 34, 42, 500, ink, letterSpacing="-2%"),
            txt("Dictation for the Mac menu bar. Your words, typed wherever your cursor is.", 18, 27, 400, sub, width=470),
            {"row": [legend("gemini", sub, 12), legend("·", sub, 12), legend("codex", sub, 12), legend("·", sub, 12),
                     legend("claude", sub, 12), legend("·", sub, 12), legend("on this mac", sub, 12)], "gap": 8, "margin": {"top": 10}}],
         "gap": 12, "at": [600, 190]},
    ]}

# ---- the reel: hold fn, words arrive, let go, writing, pasted -------------------------------------
REEL_W, REEL_H = 1280, 470
SENT = "Can we move the design review to Thursday afternoon? The morning is packed."

def pill(name, led_col, word, right=None, w=300, extra=None):
    kids = [{"row": [dict(led(True, led_col, 7), name=f"{name} light"), txt(word, 12, 16, 500, "#F2EFE8", mono=True), {"space": "fill"}] +
                    ([right] if right else []), "gap": 8, "align": "center", "width": "fill"}]
    if extra: kids.append(extra)
    return {"name": name, "column": kids, "width": w, "padding": [12, 22, 13, 22], "gap": 8, "fill": "#000000",
            "cornerRadius": {"bottom": 22}, "at": ["top center", 0, 0]}

def reel():
    key = icon("Signal", "Idle", 280, name="Reel key", animated=True)
    editor = {"name": "Editor", "column": [
        {"row": [{"row": [{"type": "ellipse", "width": 11, "height": 11, "fill": c} for c in ("#FF5F57", "#FEBC2E", "#28C840")], "gap": 7},
                 {"space": "fill"}, legend("notes", FAINT, 11)], "width": "fill", "align": "center"},
        txt("Monday", 26, 32, 600, INK, letterSpacing="-1%"),
        txt("Agenda for the week, and the things to move.", 16, 24, 400, "#4B4842", width="fill"),
        {"name": "Typed line", "row": [txt(SENT, 16, 24, 400, INK, name="Typed text", width=600)], "width": "fill"}],
        "width": 660, "padding": [18, 26, 30, 26], "gap": 12, "fill": "#FFFFFF", "cornerRadius": 14, "stroke": "#0000001A",
        "effects": [{"type": "drop-shadow", "x": 0, "y": 18, "blur": 40, "color": "#00000022"}]}
    live_words = {"name": "Live words", "text": SENT.split("?")[0] + "?", "font": "Geist 15/20 500", "color": "#F4F1EA", "width": 456}
    return {"name": "Reel", "width": REEL_W, "height": REEL_H, "fill": {"linear": ["#ECEAE5", "#D9D5CD"], "angle": 90},
            "overflow": "hidden", "stack": [
        {"width": REEL_W, "height": REEL_H, "fill": {"pattern": "dots", "size": 9, "weight": 2.2, "color": "#0000001F"}, "opacity": 0.5, "at": [0, 0]},
        {"name": "Menu bar", "width": REEL_W, "height": 32, "fill": "#F6F4F0D9", "at": [0, 0]},
        {"name": "Notch", "width": 200, "height": 32, "fill": "#000000", "cornerRadius": {"bottom": 12}, "at": ["top center", 0, 0]},
        pill("Rec", SIGNAL, "rec", {"row": [meter(6, 8), txt("0:03", 11, 15, 400, "#8F8A80", mono=True)], "gap": 8, "align": "center"},
             w=500, extra=live_words),
        pill("Writing", AMBER, "writing", w=240),
        pill("Pasted", GREEN, "pasted", txt("0.4 s", 11, 15, 400, "#8F8A80", mono=True), w=250),
        dict(editor, at=[500, 118]),
        dict(key, at=[130, 100]),
        {"name": "Hint", "text": "hold fn", "font": "Geist Mono 13/16 500", "color": MUTE, "at": [270, 400, "top center"]},
    ],
    "frameBehavior": {"loop": True, "duration": 7600, "script": [
        {"tween": "Rec", "to": {"opacity": 0}, "ms": 1},
        {"tween": "Writing", "to": {"opacity": 0}, "ms": 1, "with": "previous"},
        {"tween": "Pasted", "to": {"opacity": 0}, "ms": 1, "with": "previous"},
        {"tween": "LED lit", "to": {"opacity": 0}, "ms": 1, "with": "previous"},
        {"wait": 700},
        {"label": "press"},
        {"tween": "Face", "to": {"y": 5}, "ms": 110, "ease": "ease-out"},
        {"tween": "Dish", "to": {"y": 5}, "ms": 110, "ease": "ease-out", "with": "previous"},
        {"tween": "LED", "to": {"y": 5}, "ms": 110, "ease": "ease-out", "with": "previous"},
        {"tween": "Legend", "to": {"y": 5}, "ms": 110, "ease": "ease-out", "with": "previous"},
        {"tween": "LED lit", "to": {"opacity": 1, "y": 5}, "ms": 140, "with": "previous"},
        {"tween": "Rec", "to": {"opacity": 1}, "ms": 260, "ease": "ease-out", "with": "previous"},
        {"tween": "Live words", "by": "word", "from": {"opacity": 0, "y": 6}, "stagger": 230, "ms": 260},
        {"wait": 350},
        {"label": "release"},
        {"tween": "Face", "to": {"y": 0}, "ms": 180, "ease": "ease-out-back"},
        {"tween": "Dish", "to": {"y": 0}, "ms": 180, "ease": "ease-out-back", "with": "previous"},
        {"tween": "LED", "to": {"y": 0}, "ms": 180, "ease": "ease-out-back", "with": "previous"},
        {"tween": "Legend", "to": {"y": 0}, "ms": 180, "ease": "ease-out-back", "with": "previous"},
        {"tween": "LED lit", "to": {"opacity": 0, "y": 0}, "ms": 200, "with": "previous"},
        {"tween": "Rec", "to": {"opacity": 0}, "ms": 160, "with": "previous"},
        {"tween": "Writing", "to": {"opacity": 1}, "ms": 160, "with": "previous"},
        {"wait": 420},
        {"tween": "Writing", "to": {"opacity": 0}, "ms": 140},
        {"tween": "Pasted", "to": {"opacity": 1}, "ms": 140, "with": "previous"},
        {"tween": "Typed text", "by": "word", "from": {"opacity": 0, "y": 4}, "stagger": 22, "ms": 180, "with": "previous"},
        {"wait": 1400},
        {"tween": "Pasted", "to": {"opacity": 0}, "ms": 300},
    ]}}

def screens():
    def shot(name, file, w, h):
        return {"name": name, "width": w, "height": h, "$image": R(file), "cornerRadius": 14,
                "effects": [{"type": "drop-shadow", "x": 0, "y": 22, "blur": 50, "color": "#00000030"}]}
    return {"name": "Screens", "width": 1600, "fill": {"linear": ["#ECEAE5", "#D7D3CB"], "angle": 90}, "padding": [70, 70, 80, 70],
            "gap": 48, "column": [
        {"row": [shot("Panel shot", "panel.png", 344, 461),
                 shot("Setup shot", "onboarding-3.png", 416, 512),
                 {"name": "Settings crop", "width": 495, "height": 660, "cornerRadius": 14, "overflow": "hidden",
                  "effects": [{"type": "drop-shadow", "x": 0, "y": 22, "blur": 50, "color": "#00000030"}],
                  "column": [{"name": "Settings shot", "width": 495, "height": 876, "$image": R("settings.png")}]}], "gap": 56, "align": "start", "justify": "center", "width": "fill"},
        {"row": [shot("Notch rec", "notch-live-long.png", 480, 112), shot("Notch writing", "notch-writing.png", 480, 112),
                 shot("Notch pasted", "notch-pasted.png", 480, 112)], "gap": 10, "justify": "center", "width": "fill"}]}

nodes = [dict(hero(False), x=0, y=0), dict(hero(True), x=1340, y=0), dict(reel(), x=0, y=680), dict(screens(), x=1340, y=680)]
print(json.dumps({"nodes": nodes}))
