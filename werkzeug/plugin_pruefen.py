#!/usr/bin/env python3
"""Prüft einen Plugin-Ordner für Nische und packt ihn auf Wunsch als .nische-Datei.
Aufruf: python3 werkzeug/plugin_pruefen.py MeinPlugin/ [--pack]
Die Regeln sind dieselben, die Nische beim Laden anwendet (siehe Plugins.md)."""
import json, os, re, subprocess, sys

RECHTE = {"network", "run", "clipboard"}


def text(v):
    return isinstance(v, str) or (isinstance(v, dict) and all(isinstance(x, str) for x in v.values()) and v)


def pruefen(ordner):
    fehler, hinweise = [], []
    pfad = os.path.join(ordner, "manifest.json")
    if not os.path.isfile(pfad):
        return ["manifest.json fehlt"], hinweise, None
    try:
        m = json.load(open(pfad, encoding="utf-8"))
    except Exception as e:
        return [f"manifest.json ist kein gültiges JSON: {e}"], hinweise, None
    if m.get("schema", 1) != 1:
        fehler.append("schema muss 1 sein")
    i = m.get("id")
    if not isinstance(i, str) or len(i) > 120 or not re.match(r"^[A-Za-z0-9][A-Za-z0-9-]*(\.[A-Za-z0-9][A-Za-z0-9-]*)+$", i):
        fehler.append("id fehlt oder ist ungültig (Muster wie io.github.name.mein-plugin)")
    if not text(m.get("name")):
        fehler.append("name fehlt")
    if not isinstance(m.get("version"), str) or not re.match(r"^\d+(\.\d+){0,2}$", m.get("version", "")):
        fehler.append("version fehlt oder ist ungültig (1, 1.2 oder 1.2.3, als Text)")
    skript = m.get("script", "main.js")
    if not isinstance(skript, str) or not skript.endswith(".js") or "/" in skript or skript.startswith("."):
        fehler.append("script muss auf .js enden, ohne / und ohne Punkt am Anfang")
    else:
        sp = os.path.join(ordner, skript)
        if not os.path.isfile(sp):
            fehler.append(f"Skript {skript} fehlt")
        elif os.path.getsize(sp) > 1_048_576:
            fehler.append("Skript ist größer als 1 MB")
        else:
            code = open(sp, encoding="utf-8", errors="replace").read()
            # Wer die Notch füllt (nische.show mit expanded), muss auch die kleine Ansicht für die geteilte Seite liefern
            if "nische.show" in code and "expanded" in code and not re.search(r"\bhalf\s*:", code):
                fehler.append("half fehlt: nische.show braucht neben expanded auch die kleine Ansicht half (Plugins.md 6.3)")
    rechte = m.get("permissions", [])
    for r in rechte:
        if r not in RECHTE:
            fehler.append(f"Unbekanntes Recht {r!r}")
    for s in m.get("settings", []):
        if not isinstance(s.get("key"), str) or s.get("type") not in ("toggle", "choice", "text", "favorites") or not text(s.get("title")):
            fehler.append("settings: key, type oder title fehlt")
        elif s["type"] == "choice":
            o = s.get("options") or []
            if not o or any(not isinstance(x.get("value"), str) for x in o):
                fehler.append(f"settings {s['key']}: options fehlt, oder ein value ist kein Text")
        elif s["type"] == "favorites":
            g = s.get("groups") or []
            if not g or any(not isinstance(x.get("id"), str) or not re.match(r"^[A-Za-z0-9._-]+$", x["id"]) for x in g):
                fehler.append(f"settings {s['key']}: groups fehlt, oder eine Gruppe hat keine id")
    for t in m.get("tools", []):
        if not all(isinstance(t.get(k), str) for k in ("id", "name", "url")) or not t["url"].startswith("https://"):
            fehler.append("tools: id, name oder url (https) fehlt")
        elif not t.get("sha256") and not t.get("checksums"):
            fehler.append(f"tools {t['id']}: sha256 oder checksums fehlt")
        elif t.get("archive") and (t["archive"] != "zip" or not t.get("executable")):
            fehler.append(f"tools {t['id']}: archive muss zip sein, mit executable")
    if m.get("tools") and "run" not in rechte:
        fehler.append("tools braucht das Recht run")
    if "icon" not in m:
        hinweise.append("icon fehlt: Es erscheint ein graues Puzzleteil")
    if "minAppVersion" not in m:
        hinweise.append("minAppVersion fehlt (Empfehlung: setzen)")
    return fehler, hinweise, m


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    ordner = sys.argv[1].rstrip("/")
    fehler, hinweise, m = pruefen(ordner)
    for h in hinweise:
        print("Hinweis:", h)
    if fehler:
        for f in fehler:
            print("Fehler:", f)
        sys.exit(1)
    print(f"In Ordnung: {m['id']} {m['version']}")
    if "--pack" in sys.argv:
        ziel = ordner + ".nische"
        if os.path.exists(ziel):
            os.remove(ziel)
        subprocess.run(["ditto", "-c", "-k", "--norsrc", "--noextattr", ordner, ziel], check=True)
        groesse = os.path.getsize(ziel)
        if groesse > 5_242_880:
            os.remove(ziel)
            sys.exit("Fehler: Die Datei wäre größer als 5 MB")
        print(f"Gepackt: {ziel} ({groesse} Byte)")


if __name__ == "__main__":
    main()
