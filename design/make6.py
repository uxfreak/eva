#!/usr/bin/env python3
"""Eva, instrument language v2: parts sheet + every screen, including planned features
(history with paste-last, retry a failed recording, live text while speaking, language).
Run: facet --doc Eva-Identity.facet --page "Instrument" build @instrument.json --sync"""
import json
from keycap import icon
from ui import *

PAPER = "#E9E7E2"

def window(name, children, w=520, h=600, title=None, pad=(4, 36, 30, 36)):
    bar = {"row": [{"row": [{"type": "ellipse", "width": 12, "height": 12, "fill": c, "stroke": "#0000001A"}
                            for c in ("#FF5F57", "#FEBC2E", "#28C840")], "gap": 8},
                   {"space": "fill"}] + ([legend(title, FAINT)] if title else []),
           "padding": [14, 16], "width": "fill", "align": "center"}
    return {"name": name, "width": w, "height": h, "cornerRadius": 14, "overflow": "hidden", "stroke": "#0000002A",
            "fill": {"linear": ALU, "angle": 90},
            "effects": [{"type": "drop-shadow", "x": 0, "y": 1, "blur": 0, "color": "#FFFFFFCC"},
                        {"type": "drop-shadow", "x": 0, "y": 24, "blur": 60, "color": "#00000033"}],
            "column": [bar, {"column": children, "padding": list(pad), "width": "fill", "height": "fill", "gap": 0}]}

def stepper(i, total=3):
    return {"row": [legend(f"{i:02d}", INK), legend(f"/ {total:02d}", FAINT), {"space": "fill"},
                    {"row": [{"width": 16 if k == i - 1 else 6, "height": 4, "cornerRadius": 2,
                              "fill": SIGNAL if k == i - 1 else "#C8C3BA"} for k in range(total)], "gap": 4}],
            "width": "fill", "align": "center", "gap": 6}

def h1(text): return txt(text, 30, 34, 600, INK, letterSpacing="-2%", width="fill")
def body(text, w="fill"): return txt(text, 14, 21, 400, "#4B4842", width=w)

# ------------------------------------------------------------------ parts sheet
def part(label, node, note):
    return {"column": [{"row": [node], "padding": 18, "cornerRadius": 12, "fill": {"linear": ALU, "angle": 90}, "stroke": "#0000001A"},
                       legend(label, INK), txt(note, 11, 15, 400, MUTE, width=200)], "gap": 6}

parts = {"name": "Parts", "column": [
    {"column": [legend("eva · instrument language", MUTE),
                txt("Eva is a small instrument", 44, 48, 600, INK, letterSpacing="-3%"),
                body("Every control is a key with an LED. Status lives in a dark readout. Labels are printed legends, lowercase and numbered. "
                     "Surfaces are aluminium faceplates; the mic grille is the only texture. Signal orange is light, never paint: it appears in LEDs and on the one key that moves you forward.", 900)],
     "gap": 8},
    {"row": [
        part("key · setting", {"row": [key("sounds", 84, 46, lit=True), key("follow", 84, 46, lit=False)], "gap": 8},
             "An on/off setting is a key. LED on means on. Press to change."),
        part("key group · choice", keyrow(["gemini", "device", "claude"], "gemini", 74, 40),
             "One of several: the chosen key sits pressed, its LED lit."),
        part("primary key", key("continue", 120, 46, kind="primary", lit=True),
             "The one way forward on a screen. Orange, with its LED."),
        part("readout", display([{"row": [led(True, GREEN), dtext("ready"), {"space": "fill"}, dtext("gemini · fast", 11, "#8F8A80")], "gap": 8, "align": "center", "width": "fill"},
                                 dtext("hold fn to talk", 12)], w=230),
             "State, in mono, on dark glass. Never decoration."),
        part("legend", {"column": [{"row": [legend("01", FAINT), legend("engine", INK)], "gap": 8}, legend("streams while you speak", FAINT)], "gap": 4},
             "Printed labels: number, name, note. Lowercase mono."),
        part("grille", grille(160, 46), "The one texture: Eva listens."),
        part("meter", {"row": [meter(6)], "padding": [8, 10], "cornerRadius": 6, "fill": "#151517"}, "Level as LED segments, not a waveform."),
    ], "gap": 18, "wrap": True, "width": "fill"},
], "gap": 24, "width": "fill"}

# ------------------------------------------------------------------ onboarding
fnkey = lambda lit=False, sz=250: icon("Signal", "Listening" if lit else "Idle", sz, name="fn key", legend="fn", bare=True)

ob1 = window("01 Welcome", [
    stepper(1), {"space": 22},
    {"stack": [grille(448, 230), dict(fnkey(False, 260), at=["center", 0, 14])], "width": 448, "height": 230, "overflow": "hidden", "cornerRadius": 12},
    {"space": 24}, h1("hold fn. speak. let go."), {"space": 10},
    body("Eva types what you say wherever your cursor is, in any app. The microphone is only on while fn is down."),
    {"space": "fill"},
    {"row": [legend("about 1 minute to set up", FAINT), {"space": "fill"}, key("get started", 132, 46, kind="primary", lit=True)], "width": "fill", "align": "center"},
], title="eva · setup")

def permission(n, name, why, state):
    return {"name": f"Permission {name}", "row": [
        legend(f"{n:02d}", FAINT),
        {"column": [txt(name, 15, 20, 600), txt(why, 12, 17, 400, MUTE, width="fill")], "gap": 2, "width": "fill"},
        key("allowed" if state else "allow", 92, 44, pressed=state, lit=state)], "gap": 14, "align": "center", "width": "fill",
        "padding": [14, 0]}

def ob2(done):
    return window("02 Permissions" + (" · done" if done else ""), [
        stepper(2), {"space": 22}, h1("two switches to turn on"), {"space": 10},
        body("Eva needs to hear you, and to type for you. Press each key; macOS asks once."), {"space": 20},
        {"column": [permission(1, "Microphone", "Hears you only while fn is held", done),
                    permission(2, "Accessibility", "Types the words where your cursor is. Opens System Settings: turn Eva on there.", done)],
         "width": "fill", "dividers": "#0000001A"},
        {"space": 16},
        display([{"row": [led(done, GREEN), dtext("mic"), dtext("on" if done else "off", 12, "#8F8A80"), {"space": 18},
                          led(done, GREEN), dtext("access"), dtext("on" if done else "off", 12, "#8F8A80")], "gap": 7, "align": "center"}]),
        {"space": "fill"},
        {"row": [legend("skip for now", MUTE) if not done else legend("all set", MUTE), {"space": "fill"},
                 key("continue", 120, 46, kind="primary" if done else "plain", lit=done)], "width": "fill", "align": "center"},
    ], title="eva · setup")

def ob3(tried):
    return window("03 Try it" + (" · after" if tried else ""), [
        stepper(3), {"space": 18},
        {"row": [{"stack": [fnkey(tried, 200)], "width": 170, "height": 170, "overflow": "hidden"},
                 {"column": [h1("hold fn to talk"), body("Say a sentence, then let go. It lands below.")], "gap": 8, "width": "fill"}],
         "gap": 14, "align": "center", "width": "fill"},
        {"space": 16},
        display([{"row": [led(tried, SIGNAL if not tried else GREEN), dtext("pasted · 1.1 s" if tried else "waiting for fn", 11, "#8F8A80"), {"space": "fill"}, meter(0 if not tried else 0)], "gap": 7, "align": "center", "width": "fill"},
                 txt("Hello Eva, this is my first dictation." if tried else "—", 16, 24, 400, "#F4F1EA" if tried else "#5C5A55", mono=False)],
                pad=(12, 14)),
        {"space": 16},
        numbered(1, "language", keyrow(["auto", "english", "hindi", "more"], "auto", 74, 38), note="what you speak"),
        {"space": 14},
        numbered(2, "keys", {"row": [key("hold fn", 96, 44, pressed=True, lit=True), key("opt space", 96, 44, lit=False, sub=None),
                                      legend("toggle: press once to start, again to stop", FAINT)], "gap": 8, "align": "center"}),
        {"space": "fill"},
        {"row": [{"space": "fill"}, key("start using eva", 150, 46, kind="primary", lit=True)], "width": "fill"},
    ], h=640, title="eva · setup")

onboarding = [ob1, ob2(False), ob2(True), ob3(False), ob3(True)]

# ------------------------------------------------------------------ menu-bar panel
def glyph(state="idle", size=18, k=1, color=INK):
    ledc = {"idle": color, "listening": SIGNAL, "writing": AMBER}[state]
    return {"name": f"Glyph {state}", "draw": [
        {"rect": [1.5 * k, 2.5 * k, (size - 3) * k, (size - 4.5) * k], "radius": 4.5 * k, "stroke": color, "weight": 1.6 * k, "fill": "none"},
        {"circle": [(size - 6.2) * k, 6.6 * k, 1.8 * k], "fill": ledc}], "size": size * k}

def menubar(w=376):
    return {"name": "Menu bar", "row": [{"space": "fill"}, {"icon": "lucide:wifi", "size": 15, "color": INK},
                                        {"row": [glyph()], "padding": [2, 5], "cornerRadius": 5, "fill": "#0000001A"},
                                        txt("Mon 1 Dec  09:41", 13, 16, 500)],
            "width": w, "height": 26, "padding": [0, 12], "gap": 14, "align": "center", "fill": "#F4F1EC"}

def history_line(text, ago, app, ok=True):
    return {"row": [led(not ok, AMBER, 5) if not ok else legend(ago, FAINT),
                    txt(text, 12, 16, 400, INK if ok else "#8A5A00", maxLines=1, width="fill"),
                    legend(app, FAINT)], "gap": 8, "align": "center", "width": "fill", "padding": [5, 0]}

def panel(attention=False):
    status = display([
        {"row": [led(True, AMBER if attention else GREEN), dtext("needs attention" if attention else "ready"), {"space": "fill"},
                 dtext("gemini · fast", 11, "#8F8A80")], "gap": 8, "align": "center", "width": "fill"},
        {"row": [dtext("hold fn to talk", 12), {"space": "fill"}, dtext("opt space toggles", 11, "#8F8A80")], "width": "fill"}])
    kids = [{"row": [txt("eva", 18, 20, 650, INK, letterSpacing="-3%"), {"type": "ellipse", "width": 5, "height": 5, "fill": SIGNAL, "alignSelf": "start"},
                     {"space": "fill"}, grille(120, 18)], "gap": 2, "align": "center", "width": "fill"},
            status]
    if attention:
        kids.append({"name": "Fix", "row": [led(True, AMBER), {"column": [txt("Accessibility is off", 12, 16, 600),
                                                                          txt("Eva hears you but can’t type.", 11, 15, 400, MUTE)], "gap": 1, "width": "fill"},
                                            key("fix", 58, 38, kind="plain", lit=False)], "gap": 10, "align": "center", "width": "fill",
                     "padding": [10, 12], "cornerRadius": 10, "fill": "#F6E7C8", "stroke": "#E6C98F"})
    kids += [
        numbered(1, "recent", {"column": [history_line("Ship the new icon on Friday, and send the deck.", "2m", "notes"),
                                          history_line("Didn’t get through · audio kept", "", "mail", ok=False),
                                          history_line("Can we move the review to Thursday afternoon?", "1h", "slack")],
                               "width": "fill", "dividers": "#0000000F"}, note="cmd shift v: paste last"),
        {"row": [key("paste last", 98, 38, sub=None), key("retry", 70, 38, lit=True if attention else False), key("history", 86, 38)], "gap": 6},
        numbered(2, "engine", keyrow(["gemini", "device", "claude"], "gemini", 98, 38)),
        numbered(3, "delivery", keyrow(["fast", "recorded"], "fast", 150, 38), note="streams while you speak"),
        numbered(4, "style", keyrow(["regular", "smart"], "regular", 150, 38), note="word for word"),
        numbered(5, "language", keyrow(["auto", "english", "hindi", "…"], "auto", 72, 38)),
        numbered(6, "switches", {"row": [key("push fn", 72, 46, lit=True), key("login", 72, 46, lit=True),
                                          key("sounds", 72, 46, lit=True), key("follow", 72, 46, lit=False)], "gap": 6}),
        numbered(7, "input", {"row": [display([dtext("macbook pro mic  v", 11)], pad=(9, 10)), key("siri", 64, 38, lit=False)], "gap": 6, "width": "fill", "align": "center"},
                 note="eva only"),
        {"row": [legend("v1.0 (10)", FAINT), {"space": "fill"}, legend("key: " + ("missing" if attention else "keychain"), FAINT), key("quit", 56, 32)],
         "gap": 10, "align": "center", "width": "fill"},
    ]
    return {"name": "Panel" + (" · attention" if attention else ""), "column": [menubar(), dict(faceplate(kids, w=344), margin=[6, 0, 0, 16])], "gap": 0, "width": 376}

# ------------------------------------------------------------------ panel v2: status, recent, two quick choices
def quick(label, options, selected, w):
    return {"row": [legend(label, MUTE), {"space": "fill"}, keyrow(options, selected, w, 34)], "width": "fill", "align": "center"}

def panel2(attention=False):
    status = display([
        {"row": [led(True, AMBER if attention else GREEN), dtext("can’t type yet" if attention else "ready"), {"space": "fill"},
                 dtext("gemini fast", 11, "#8F8A80")], "gap": 8, "align": "center", "width": "fill"},
        dtext("turn on accessibility" if attention else "hold fn to talk", 12, "#EDEAE3")])
    kids = [{"row": [txt("eva", 18, 20, 650, INK, letterSpacing="-3%"), {"type": "ellipse", "width": 5, "height": 5, "fill": SIGNAL, "alignSelf": "start"},
                     {"space": "fill"}, grille(120, 18)], "gap": 2, "align": "center", "width": "fill"},
            status]
    if attention:
        kids.append({"row": [txt("Eva hears you but can’t type into apps.", 12, 17, 400, "#5C3D00", width="fill"),
                             key("fix", 58, 36, kind="primary", lit=True)], "gap": 10, "align": "center", "width": "fill",
                     "padding": [10, 12], "cornerRadius": 10, "fill": "#F3E3C2", "stroke": "#E3C68C"})
    kids += [
        {"column": [{"row": [legend("recent", INK), {"space": "fill"}, legend("cmd shift v pastes last", FAINT)], "width": "fill"},
                    {"column": [history_line("Ship the new icon on Friday, and send the deck.", "2m", "notes"),
                                history_line("Didn’t go through · tap retry", "", "mail", ok=False),
                                history_line("Can we move the review to Thursday afternoon?", "1h", "slack")],
                     "width": "fill", "dividers": "#0000000F"},
                    {"row": [key("paste last", 100, 36), key("retry", 66, 36, lit=True), {"space": "fill"}, key("history", 82, 36)], "gap": 6, "width": "fill"}],
         "gap": 8, "width": "fill"},
        {"width": "fill", "height": 1, "fill": "#0000001A"},
        quick("text", ["as said", "tidied"], "as said", 78),
        quick("language", ["auto", "english", "hindi"], "auto", 74),
        {"width": "fill", "height": 1, "fill": "#0000001A"},
        {"row": [key("settings", 92, 34), {"space": "fill"}, legend("v1.0", FAINT), key("quit", 56, 34)], "gap": 10, "align": "center", "width": "fill"},
    ]
    return {"name": "Panel v2" + (" · attention" if attention else ""), "column": [menubar(), dict(faceplate(kids, w=344, gap=14), margin=[6, 0, 0, 16])], "gap": 0, "width": 376}

# ------------------------------------------------------------------ settings window: three plain groups
def choice(title, sub, selected, note=None):
    return {"name": f"Choice {title}", "row": [
        key("", 30, 30, pressed=selected, lit=selected),
        {"column": [{"row": [txt(title, 14, 19, 600 if selected else 500), *( [legend(note, SIGNAL if selected else FAINT)] if note else [])], "gap": 8, "align": "center"},
                    txt(sub, 12, 17, 400, MUTE, width="fill")], "gap": 1, "width": "fill"}],
        "gap": 12, "align": "center", "width": "fill", "padding": [9, 10], "cornerRadius": 10,
        **({"fill": "#FFFFFF73", "stroke": "#0000001A"} if selected else {})}

def setting(title, sub, control):
    return {"row": [{"column": [txt(title, 14, 19, 500), txt(sub, 12, 17, 400, MUTE, width="fill")] if sub else [txt(title, 14, 19, 500)], "gap": 1, "width": "fill"}, control],
            "gap": 16, "align": "center", "width": "fill", "padding": [10, 0]}

def group(n, title, rows):
    return {"name": f"Group {title}", "row": [
        {"column": [legend(f"{n:02d}", FAINT), txt(title, 15, 20, 600)], "gap": 4, "width": 120},
        {"column": rows, "width": "fill", "dividers": "#0000000F"}], "gap": 20, "width": "fill", "align": "start", "padding": [18, 0]}

settings_window = window("Settings", [
    {"row": [txt("settings", 26, 30, 600, INK, letterSpacing="-2%"), {"space": "fill"},
             display([{"row": [led(True, GREEN), dtext("gemini key loaded", 11, "#8F8A80")], "gap": 7, "align": "center"}], w="hug", pad=(8, 10))],
     "width": "fill", "align": "center"},
    {"column": [
        group(1, "listening", [
            setting("Hold fn to talk", "Speak while fn is down; let go to type", key("on", 56, 36, pressed=True, lit=True)),
            setting("Toggle shortcut", "Press once to start, again to stop", key("opt space", 96, 36)),
            setting("Microphone", "Only Eva uses it; the Mac default stays", display([dtext("macbook pro mic   v", 11)], w=190, pad=(8, 10))),
            setting("Siri Remote", "Hold Siri to dictate, Back cancels", key("off", 56, 36, lit=False))]),
        group(2, "transcription", [
            choice("Gemini, fast", "Streams while you speak. Text in under a second.", True, note="default"),
            choice("Gemini, after you let go", "Uploads the recording when you release. Steadier on weak networks.", False),
            choice("On this Mac", "Nothing leaves the Mac. Slower, less accurate.", False),
            choice("Claude", "Uses your Claude Code sign-in.", False),
            {"space": 6},
            setting("Text", "As said keeps your words; tidied fixes fillers and punctuation", keyrow(["as said", "tidied"], "as said", 78, 34)),
            setting("Language", None, keyrow(["auto", "english", "hindi", "more"], "auto", 74, 34))]),
        group(3, "general", [
            setting("Open at login", None, key("on", 56, 36, pressed=True, lit=True)),
            setting("Sounds", "A soft click on press and release", key("on", 56, 36, pressed=True, lit=True)),
            setting("Follow cursor", "Show the readout by your text instead of the notch (beta)", key("off", 56, 36, lit=False))]),
    ], "width": "fill", "dividers": "#0000001A"},
], w=660, h=980, title="eva · settings", pad=(4, 32, 26, 32))

# ------------------------------------------------------------------ notch / live
def pill(kind):
    spec = {
        "listening": (SIGNAL, "rec", "0:04", True, None),
        "live": (SIGNAL, "rec", "0:07", True, "…so the review moves to thurs"),
        "writing": (AMBER, "writing", "", False, None),
        "pasted": (GREEN, "pasted", "1.1 s", False, None),
        "nothing heard": ("#6B6B6F", "nothing heard", "", False, None),
        "failed": (AMBER, "didn’t go through", "retry", False, None),
        "no text field": (AMBER, "copied", "no text field", False, None),
        "cancelled": ("#6B6B6F", "cancelled", "esc", False, None)}[kind]
    c, word, right, meter_on, live = spec
    top = {"row": [led(True, c, 7), dtext(word, 12, "#F2EFE8", 500), {"space": "fill"}] + ([meter(6, 8)] if meter_on else []) +
                  ([dtext(right, 11, "#8F8A80")] if right else []), "gap": 8, "align": "center", "width": "fill"}
    kids = [top] + ([txt(live, 13, 18, 400, "#CFCAC0", width="fill", maxLines=1)] if live else [])
    return {"name": f"Pill {kind}", "column": kids, "width": 280 if live else 230, "padding": [9, 14, 10, 14], "gap": 5,
            "fill": "#050506", "cornerRadius": {"bottom": 18}}

NOTE = {"listening": "fn down. LED and meter.", "live": "Live text: the words as Gemini hears them, before you let go.",
        "writing": "fn up. Amber while the final text arrives.", "pasted": "Done. Folds away after a beat.",
        "nothing heard": "Silence: nothing typed.", "failed": "Audio is kept. Retry from here or from recent.",
        "no text field": "Nowhere to type: the words are on the clipboard.", "cancelled": "Escape while listening."}

def notch_cell(k):
    return {"column": [{"stack": [{"width": 300, "height": 96, "fill": {"linear": ["#CFC8BC", "#B9B1A3"], "angle": 90}},
                                  {"width": 150, "height": 18, "fill": "#050506", "cornerRadius": {"bottom": 9}, "at": ["top center", 0, 0]},
                                  dict(pill(k), at=["top center", 0, 0])], "width": 300, "height": 96, "overflow": "hidden", "cornerRadius": 10},
                       legend(k, INK), txt(NOTE[k], 11, 15, 400, MUTE, width=280)], "gap": 6}

# ------------------------------------------------------------------ history window
def hrow(when, app, text, dur, mode, state="ok", selected=False):
    left = led(state != "ok", AMBER, 6) if state != "ok" else legend(when, FAINT)
    actions = ([key("retry", 64, 34, lit=True)] if state != "ok" else [key("paste", 64, 34), key("copy", 58, 34)])
    return {"name": f"History {when}", "row": [
        {"row": [left], "width": 54},
        {"column": [txt(text, 13, 19, 400, INK if state == "ok" else "#7A5200", width="fill", maxLines=2),
                    {"row": [legend(app, FAINT), legend("·", FAINT), legend(dur, FAINT), legend("·", FAINT), legend(mode, FAINT)], "gap": 5}],
         "gap": 4, "width": "fill"}] + actions,
        "gap": 12, "align": "center", "width": "fill", "padding": [12, 14], "cornerRadius": 10,
        **({"fill": "#FFFFFF8C", "stroke": "#0000001A"} if selected else {})}

history = window("History", [
    {"row": [txt("history", 26, 30, 600, INK, letterSpacing="-2%"), {"space": "fill"},
             display([dtext("search   cmd f", 11, "#8F8A80")], w=220, pad=(8, 10))], "width": "fill", "align": "center"},
    {"space": 6},
    {"row": [legend("kept on this mac · last 30 days · audio kept only for failed ones", FAINT), {"space": "fill"},
             keyrow(["all", "failed"], "all", 60, 32)], "width": "fill", "align": "center"},
    {"space": 14},
    legend("today", INK), {"space": 4},
    {"column": [hrow("09:41", "notes", "Ship the new icon on Friday, and send the deck to the team before lunch.", "6 s", "regular", selected=True),
                hrow("09:12", "mail", "Didn’t go through: network dropped. Audio kept (14 s).", "14 s", "fast", state="failed"),
                hrow("08:55", "slack", "Can we move the review to Thursday afternoon? Morning is packed.", "5 s", "smart"),
                hrow("08:31", "terminal", "git commit with message: prefetch live tokens and keep a standby session", "7 s", "regular")],
     "gap": 2, "width": "fill"},
    {"space": 14}, legend("yesterday", INK), {"space": 4},
    {"column": [hrow("18:20", "figma", "Make the LED amber while text is still arriving.", "4 s", "regular"),
                hrow("17:02", "notes", "Groceries: oat milk, coffee beans, lemons and the good bread.", "6 s", "smart")], "gap": 2, "width": "fill"},
    {"space": "fill"},
    {"row": [legend("cmd shift v pastes the last one anywhere", FAINT), {"space": "fill"}, key("clear", 64, 34), key("export", 70, 34)],
     "gap": 6, "width": "fill", "align": "center"},
], w=640, h=720, title="eva · history", pad=(4, 28, 22, 28))

# ------------------------------------------------------------------ quit
quit_dialog = faceplate([
    {"row": [{"stack": [icon("Signal", "Idle", 64, name="Quit icon")], "width": 52, "height": 52}, {"column": [txt("Quit eva?", 15, 20, 650),
             txt("fn stops typing for you until you open Eva again.", 12, 17, 400, MUTE, width=180)], "gap": 2}], "gap": 10, "align": "center"},
    {"row": [key("cancel", 120, 42), key("quit", 120, 42, kind="primary", lit=True)], "gap": 8}], w=280, name="Quit dialog")

def section(title, sub, content):
    return {"name": title, "column": [{"row": [legend(title, INK), legend(sub, FAINT)], "gap": 14, "align": "center"}, content],
            "gap": 18, "width": "fill"}

board = {"name": "Instrument", "x": 0, "y": 0, "width": 2860, "fill": PAPER, "padding": 56, "gap": 56, "color": INK, "column": [
    parts,
    section("onboarding", "three steps, five states · language and keys are set while trying it", {"row": onboarding, "gap": 28, "align": "start", "padding": [0, 0, 30, 0]}),
    section("menu-bar panel · settings · history", "the panel shows status, recent and two quick choices; everything else lives in settings",
            {"row": [panel2(False), panel2(True), settings_window, history, {"column": [legend("menu-bar glyph", INK),
                     {"row": [{"column": [{"row": [glyph(s)], "width": 54, "height": 34, "justify": "center", "align": "center", "cornerRadius": 7, "fill": "#F4F1EC"},
                                          glyph(s, k=3), legend(s, MUTE)], "gap": 8, "align": "center"} for s in ("idle", "listening", "writing")], "gap": 16},
                     {"space": 20}, legend("quit", INK), quit_dialog], "gap": 12}], "gap": 40, "align": "start", "padding": [0, 0, 30, 0]}),
    section("while dictating", "the notch readout; live text shows what Gemini hears before you let go",
            {"row": [notch_cell(k) for k in NOTE], "gap": 18, "align": "start", "wrap": True, "width": "fill"}),
]}
print(json.dumps({"nodes": [board]}))
