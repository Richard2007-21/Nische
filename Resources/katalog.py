"""Erzeugt Resources/diktat-katalog.json aus dem Modell-Katalog der App Handy (github.com/cjpais/Handy).
Aufruf: python3 Resources/katalog.py <Pfad zu Handys src-tauri/src/catalog/catalog.json> [Stand als Text]
Übernommen werden die Modelle zur Spracherkennung mit ihrer Standard-Fassung (meist Q8_0), ohne die Riesen über 6 GB."""
import json, sys, os

quelle = sys.argv[1]
stand = sys.argv[2] if len(sys.argv) > 2 else ""
c = json.load(open(quelle))
out = []
for m in c["models"]:
    if m.get("role") != "asr":
        continue
    f = m["files"][m["quant"]]
    if f["size"] > 6_000_000_000:
        continue
    cap = m["capabilities"]
    out.append({
        "id": m["id"], "name": m["name"], "beschreibung": m.get("description", ""),
        "repository": m["repository"], "revision": m["revision"], "familie": m["family"],
        "parameter": m.get("parameters", ""), "sprachen": m["languages"], "live": cap["streaming"],
        "sprachErkennung": cap["languageDetection"], "empfohlen": bool(m.get("curated")),
        "datei": f["filename"], "groesse": f["size"], "sha256": f["sha256"],
    })
ziel = os.path.join(os.path.dirname(os.path.abspath(__file__)), "diktat-katalog.json")
json.dump({"quelle": "Handy (github.com/cjpais/Handy, src-tauri/src/catalog/catalog.json)" + (", " + stand if stand else ""),
           "engine": c.get("transcribeCpp", ""), "modelle": out}, open(ziel, "w"), ensure_ascii=False, indent=0)
print(len(out), "Modelle →", ziel)
