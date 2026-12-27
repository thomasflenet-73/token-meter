#!/usr/bin/env python3
"""Fabrique la table des prix livrée avec l'app : Sources/TokenMeterKit/BundledPrices.swift.

    python3 tools/make-prices.py                                   # télécharge models.dev et LiteLLM
    python3 tools/make-prices.py --models-dev api.json --litellm prices.json --date 2026-12-27

Trois ingrédients, gardés tels quels pour que l'app les lise avec le même code
que son rafraîchissement quotidien (`PriceSources.swift`) :
1. models.dev (https://models.dev/api.json, licence MIT) : les fournisseurs que
   l'app suit, leurs modèles de texte, seulement leurs prix et leur date de sortie.
2. LiteLLM (model_prices_and_context_window.json, licence MIT) : les modèles de
   ces fournisseurs que models.dev ne donne plus (modèles retirés), sans les
   instantanés datés.
3. tools/prices/official.json (tools/official-prices.py) : les prix relevés sur
   les pages officielles d'Anthropic et d'OpenAI, avec l'adresse et la date. Ils
   passent avant les deux autres, et donnent les modes (rapide, économique…).

Le script compare aussi models.dev et LiteLLM aux prix officiels, et affiche
chaque désaccord : à relire avant d'enregistrer.
"""
import argparse
import datetime
import json
import os
import re
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "Sources", "TokenMeterKit", "BundledPrices.swift")
OFFICIAL = os.path.join(HERE, "prices", "official.json")
MODELS_DEV = "https://models.dev/api.json"
LITELLM = "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"

# Same lists as PriceSources.swift: the providers whose models the app prices,
# and LiteLLM's name for each.
PROVIDERS = ["anthropic", "openai", "google", "deepseek", "xai", "mistral", "moonshotai", "zai", "alibaba"]
LITELLM_PROVIDERS = {"anthropic": "anthropic", "openai": "openai", "gemini": "google", "deepseek": "deepseek",
                     "xai": "xai", "mistral": "mistral", "moonshot": "moonshotai", "zai": "zai", "dashscope": "alibaba"}
DATED = re.compile(r"-(\d{8}|\d{4}-\d{2}-\d{2})$")


def load(path, url):
    if path:
        return json.load(open(path, encoding="utf-8"))
    request = urllib.request.Request(url, headers={"User-Agent": "TokenMeter"})
    with urllib.request.urlopen(request, timeout=60) as r:
        return json.loads(r.read())


def is_text(cost):
    return isinstance(cost, dict) and isinstance(cost.get("input"), (int, float)) and isinstance(cost.get("output"), (int, float))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--models-dev")
    parser.add_argument("--litellm")
    parser.add_argument("--date", default=datetime.date.today().isoformat())
    # The moment the table is made: two tables made the same day stay apart, so
    # a Mac that took the first one takes the second one too.
    parser.add_argument("--built", default=datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    args = parser.parse_args()
    md = load(args.models_dev, MODELS_DEV)
    ll = load(args.litellm, LITELLM)
    official = json.load(open(OFFICIAL, encoding="utf-8"))

    trimmed, known = {}, set()
    for pid in PROVIDERS:
        models = {}
        for mid, m in sorted(md.get(pid, {}).get("models", {}).items()):
            if not is_text(m.get("cost")):
                continue
            keep = {"cost": m["cost"]}
            if m.get("release_date"):
                keep["release_date"] = m["release_date"]
            models[mid] = keep
            known.add(mid)
        trimmed[pid] = {"models": models}

    gaps = {}
    for key, v in sorted(ll.items()):
        if not isinstance(v, dict) or v.get("mode") not in ("chat", "responses"):
            continue
        provider = LITELLM_PROVIDERS.get(v.get("litellm_provider"))
        mid = key.split("/", 1)[1] if "/" in key else key
        if not provider or DATED.search(mid) or mid in known or mid in gaps:
            continue
        if not isinstance(v.get("input_cost_per_token"), (int, float)) or not isinstance(v.get("output_cost_per_token"), (int, float)):
            continue
        keep = {k: x for k, x in v.items() if "cost" in k and isinstance(x, (int, float))}
        keep["litellm_provider"] = v["litellm_provider"]
        gaps[mid] = keep

    # What the sources say against the official pages (dollars per million).
    def per_million(x):
        return None if x is None else round(x * 1e6, 6)
    disagreements = []
    for mid, o in sorted(official["models"].items()):
        p = o.get("price") or {}
        src = None
        for pid in PROVIDERS:
            m = trimmed[pid]["models"].get(mid)
            if m:
                c = m["cost"]
                src = ("models.dev", {"input": c.get("input"), "output": c.get("output"), "cacheRead": c.get("cache_read")})
                break
        if not src and mid in gaps:
            g = gaps[mid]
            src = ("LiteLLM", {"input": per_million(g.get("input_cost_per_token")), "output": per_million(g.get("output_cost_per_token")),
                               "cacheRead": per_million(g.get("cache_read_input_token_cost"))})
        if not src:
            disagreements.append("%s : officiel seulement (ni models.dev ni LiteLLM)" % mid)
            continue
        for k in ("input", "output", "cacheRead"):
            a, b = p.get(k), src[1].get(k)
            if a is not None and b is not None and abs(a - b) > 1e-9 * max(1, abs(a)):
                disagreements.append("%s : %s officiel %s, %s %s" % (mid, k, a, src[0], b))

    bundle = {"format": 1, "built": args.date, "modelsDev": trimmed, "liteLLM": gaps, "official": official}
    text = json.dumps(bundle, indent=1, sort_keys=True, ensure_ascii=False)
    assert '"""' not in text
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("// Made by tools/make-prices.py from models.dev, LiteLLM and tools/prices/official.json. Do not edit.\n")
        f.write("// The price table the app ships with: used until a daily refresh brings a newer one.\n\n")
        f.write("enum BundledPrices {\n")
        f.write("    static let built = \"%s\"\n" % args.built)
        f.write("    static let json = #\"\"\"\n")
        f.write(text)
        f.write("\n\"\"\"#\n}\n")
    n = sum(len(trimmed[p]["models"]) for p in PROVIDERS)
    print("BundledPrices.swift : %d modèles de models.dev, %d de LiteLLM, %d prix officiels, %d Ko"
          % (n, len(gaps), len(official["models"]), len(text) // 1024))
    for line in disagreements:
        print("  désaccord :", line)


if __name__ == "__main__":
    main()
