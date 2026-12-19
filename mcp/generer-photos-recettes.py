#!/usr/bin/env python3
"""Crée une photo réaliste pour chaque recette avec Gemini (Google).

Usage (depuis le dossier du projet) :
    python mcp/generer-photos-recettes.py            # toutes les recettes
    python mcp/generer-photos-recettes.py tiramisu   # seulement certaines
    python mcp/generer-photos-recettes.py --manquantes

Clé : variable GEMINI_API_KEY. Une recette déjà générée par Gemini est sautée,
donc le script peut être relancé s'il s'arrête en cours de route.
Les photos sont enregistrées en JPEG 960x720 dans photos/<recette>.jpg et
recettes.json est mis à jour (photo + crédit).
"""
import base64
import io
import json
import os
import sys
import time
import urllib.error
import urllib.request

from PIL import Image

RACINE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FICHIER = os.path.join(RACINE, "recettes.json")
MODELE = os.environ.get("GEMINI_IMAGE_MODEL", "gemini-2.5-flash-image")
CLE = os.environ.get("GEMINI_API_KEY", "proxy-injected")
CREDIT = "Image générée par IA (Gemini)"


def description(r):
    ingr = ", ".join(i["nom"] for i in r.get("ingredients", [])[:6])
    return (
        f"Professional, realistic food photograph of the French home-cooked dish « {r['nom']} » "
        f"({r.get('categorie', 'plat')}), main ingredients: {ingr}. "
        "Served on a simple plate or bowl on a light wooden kitchen table, natural soft daylight, "
        "shallow depth of field, appetizing, true-to-life colors, 4:3 landscape framing, "
        "no text, no watermark, no hands, no people."
    )


def generer(texte):
    corps = json.dumps({
        "contents": [{"parts": [{"text": texte}]}],
        "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": "4:3"}},
    }).encode()
    req = urllib.request.Request(
        f"https://generativelanguage.googleapis.com/v1beta/models/{MODELE}:generateContent",
        data=corps,
        headers={"Content-Type": "application/json", "x-goog-api-key": CLE},
    )
    for essai in range(4):
        try:
            with urllib.request.urlopen(req, timeout=120) as rep:
                donnees = json.load(rep)
            break
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors="replace")
            if e.code in (429, 500, 503) and essai < 3:
                time.sleep(20 * (essai + 1))
                continue
            raise SystemExit(f"Gemini a répondu {e.code} : {msg[:400]}")
    for part in donnees.get("candidates", [{}])[0].get("content", {}).get("parts", []):
        if part.get("inlineData", {}).get("data"):
            return base64.b64decode(part["inlineData"]["data"])
    raise RuntimeError("pas d'image dans la réponse : " + json.dumps(donnees)[:300])


def en_jpeg(octets, chemin):
    img = Image.open(io.BytesIO(octets)).convert("RGB")
    l, h = img.size
    if l / h > 4 / 3:  # recadre au format 4:3
        nl = int(h * 4 / 3)
        img = img.crop(((l - nl) // 2, 0, (l - nl) // 2 + nl, h))
    else:
        nh = int(l * 3 / 4)
        img = img.crop((0, (h - nh) // 2, l, (h - nh) // 2 + nh))
    img.resize((960, 720), Image.LANCZOS).save(chemin, "JPEG", quality=85, optimize=True)


def main():
    args = sys.argv[1:]
    recettes = json.load(open(FICHIER, encoding="utf-8"))
    if "--manquantes" in args:
        cibles = [k for k, r in recettes.items() if not r.get("photo")]
    elif args:
        cibles = [k for k in args if k in recettes]
    else:
        cibles = list(recettes)
    cibles = [k for k in cibles if recettes[k].get("credit") != CREDIT or k in args]
    print(f"{len(cibles)} photo(s) à créer avec {MODELE}")
    erreurs = []
    for n, cle in enumerate(cibles, 1):
        r = recettes[cle]
        try:
            en_jpeg(generer(description(r)), os.path.join(RACINE, "photos", f"{cle}.jpg"))
        except RuntimeError as e:
            print(f"[{n}/{len(cibles)}] {r['nom']} : ÉCHEC ({e})")
            erreurs.append(cle)
            continue
        r["photo"] = f"photos/{cle}.jpg"
        r["credit"] = CREDIT
        with open(FICHIER, "w", encoding="utf-8") as f:  # sauvegarde après chaque photo
            json.dump(recettes, f, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        print(f"[{n}/{len(cibles)}] {r['nom']} : OK")
    if erreurs:
        print("À relancer :", " ".join(erreurs))


if __name__ == "__main__":
    main()
