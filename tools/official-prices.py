#!/usr/bin/env python3
"""Relève les prix officiels de Claude et de GPT, avec l'adresse et la date de
chaque vérification, dans tools/prices/official.json.

    python3 tools/official-prices.py                      # lit les pages en ligne
    python3 tools/official-prices.py --pages <dossier>    # lit des pages déjà téléchargées

Sources (pages officielles des éditeurs, en markdown) :
- Anthropic : https://platform.claude.com/docs/en/about-claude/pricing.md
- OpenAI : https://developers.openai.com/api/docs/pricing.md, puis la page de
  chaque modèle GPT que la page des prix ne donne pas
  (https://developers.openai.com/api/docs/models/<id>.md).

Ce qui est relevé, en dollars par million de tokens : entrée, écriture en cache
(5 min et 1 h chez Anthropic, 30 min et 12 h chez OpenAI), lecture du cache,
sortie, le palier des longues demandes (seuil et prix), et le prix des modes
(rapide, économique…) en facteur du prix standard. Un modèle qu'aucune page ne
donne n'est pas dans le fichier : il reste « non confirmé à la source ».

La liste des modèles GPT à chercher est celle de tools/prices/gpt-models.txt
(modèles vus dans les journaux de Codex, et ceux de models.dev et de LiteLLM).
Aucune requête ne porte d'information sur la personne : une adresse fixe, un
nom de programme générique.
"""
import argparse
import datetime
import json
import os
import re
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "prices", "official.json")
GPT_LIST = os.path.join(HERE, "prices", "gpt-models.txt")
ANTHROPIC = "https://platform.claude.com/docs/en/about-claude/pricing.md"
OPENAI = "https://developers.openai.com/api/docs/pricing.md"
OPENAI_MODEL = "https://developers.openai.com/api/docs/models/%s.md"


def fetch(url, pages):
    """The page as text: from the folder of saved pages when given, else online."""
    if pages:
        name = re.sub(r"[^A-Za-z0-9._-]", "_", url)
        path = os.path.join(pages, name)
        if os.path.exists(path):
            return open(path, encoding="utf-8").read()
    request = urllib.request.Request(url, headers={"User-Agent": "TokenMeter"})
    with urllib.request.urlopen(request, timeout=30) as r:
        if r.status != 200:
            return None
        text = r.read().decode("utf-8")
    if pages:
        os.makedirs(pages, exist_ok=True)
        open(os.path.join(pages, re.sub(r"[^A-Za-z0-9._-]", "_", url)), "w", encoding="utf-8").write(text)
    return text


def dollars(cell):
    """'$0.20 / MTok<sup>1</sup>' -> 0.2 ; '-' -> None."""
    m = re.search(r"\$([0-9][0-9,]*(?:\.[0-9]+)?)", cell)
    return float(m.group(1).replace(",", "")) if m else None


def cells(line):
    return [c.strip() for c in line.strip().strip("|").split("|")]


def claude_id(name):
    """'Claude Opus 4.1 ([retired…])' -> 'claude-opus-4-1'."""
    name = re.sub(r"\(.*", "", name).strip()
    m = re.fullmatch(r"Claude (\w+) (\d+(?:\.\d+)?)", name)
    if not m:
        return None
    return "claude-%s-%s" % (m.group(1).lower(), m.group(2).replace(".", "-"))


def ratio(a, b):
    return round(a / b, 6) if a and b else None


def anthropic(text, today):
    models = {}
    lines = text.splitlines()
    # The table of every model.
    start = next(i for i, l in enumerate(lines) if l.startswith("| Model | Base input tokens"))
    for line in lines[start + 2:]:
        if not line.startswith("|"):
            break
        c = cells(line)
        mid = claude_id(c[0])
        if not mid:
            print("  Anthropic : ligne non comprise :", c[0], file=sys.stderr)
            continue
        price = {"input": dollars(c[1]), "cacheWrite5m": dollars(c[2]), "cacheWrite1h": dollars(c[3]),
                 "cacheRead": dollars(c[4]), "output": dollars(c[5])}
        entry = models.setdefault(mid, {"provider": "anthropic", "url": ANTHROPIC.removesuffix(".md"), "date": today})
        over = re.search(r"for prompts over ([0-9,]+) tokens", c[0])
        if over:
            entry["long"] = price
            entry["threshold"] = int(over.group(1).replace(",", ""))
        else:
            entry["price"] = price
    # Fast mode: a price for input and output; the factor is checked on both.
    start = next(i for i, l in enumerate(lines) if l.startswith("### Fast mode pricing"))
    for line in lines[start:]:
        if line.startswith("### Batch"):
            break
        if not line.startswith("| Claude"):
            continue
        c = cells(line)
        mid = claude_id(c[0])
        base = models.get(mid, {}).get("price")
        if not base:
            print("  Anthropic : mode rapide d'un modèle sans prix :", c[0], file=sys.stderr)
            continue
        fin, fout = ratio(dollars(c[1]), base["input"]), ratio(dollars(c[2]), base["output"])
        if fin != fout:
            print("  Anthropic : mode rapide non proportionnel :", mid, fin, fout, file=sys.stderr)
            continue
        models[mid].setdefault("modes", {})["fast"] = [{"factor": fin, "long": True}]
    # Data residency: "Claude 4.6 and later models" pay 1.1x with inference_geo us.
    if "For Claude 4.6 and later models, specifying US-only inference" not in text:
        sys.exit("Anthropic : la règle de la région a changé, relire la page")
    for mid, entry in models.items():
        m = re.match(r"claude-\w+-(\d+)(?:-(\d+))?$", mid)
        version = (int(m.group(1)), int(m.group(2) or 0))
        entry["region"] = version >= (4, 6)
    if "web search costs **$10 USD per 1,000 searches**" not in text:
        sys.exit("Anthropic : le prix de la recherche web a changé, relire la page")
    return models


SECTIONS = {"### Standard pricing data": None, "### Fast pricing data": "fast",
            "### Ultrafast pricing data": "ultrafast", "#### Batch": "batch", "#### Flex": "flex"}


def gpt_name(cell):
    return re.sub(r"\s*\(.*\)$", "", cell).strip()


def openai_page(text, today):
    """The flagship tables of the pricing page: standard prices, then each mode as a factor."""
    models, modes = {}, {}
    section = "skip"
    url = OPENAI.removesuffix(".md")
    for line in text.splitlines():
        s = line.strip()
        if s in SECTIONS:
            section = SECTIONS[s]
            continue
        if s.startswith("<a id=\"image-tokens\"") or s.startswith("Multimodal models"):
            section = "skip"
        if section == "skip" or not s.startswith("| gpt-"):
            continue
        c = cells(s)
        name = gpt_name(c[0])
        values = [dollars(x) for x in c[1:]]
        if len(values) == 10:   # short then long: input, output, cached, 30m write, 12h write
            short = {"input": values[0], "output": values[1], "cacheRead": values[2],
                     "cacheWrite5m": values[3], "cacheWrite1h": values[4]}
            long = {"input": values[5], "output": values[6], "cacheRead": values[7],
                    "cacheWrite5m": values[8], "cacheWrite1h": values[9]}
        elif len(values) == 3:  # input, output, cached
            short = {"input": values[0], "output": values[1], "cacheRead": values[2]}
            long = None
        else:
            continue
        if section is None:
            entry = models.setdefault(name, {"provider": "openai", "url": url, "date": today})
            entry["price"] = short
            if long and long["input"] is not None:
                entry["long"] = long
                entry["threshold"] = 272000
        else:
            modes.setdefault(name, {})[section] = (short, long)
    if "Above 272,000 input tokens, Long rates apply to all input and output tokens in that request" not in text:
        sys.exit("OpenAI : la règle des longues demandes a changé, relire la page")
    if "$10.00 / 1k calls + Search content tokens billed at model rates." not in text:
        sys.exit("OpenAI : le prix de la recherche web a changé, relire la page")
    # The specialized models (Codex, search, healthcare, law…): a "Category | Model" table,
    # standard prices first, then fast ones under a second table.
    special = text[text.find('<a id="specialized-models"></a>'):text.find('<a id="built-in-tools"></a>')]
    part = None
    for line in special.splitlines():
        s = line.strip()
        if s in ("Standard", "Fast"):
            part = s
            continue
        if not s.startswith("|") or part is None:
            continue
        c = cells(s)
        if len(c) < 5 or not re.match(r"gpt-", gpt_name(c[1]) if "(" in c[1] else c[1]):
            continue
        name = gpt_name(c[1])
        context = "long" if "(long context)" in c[1] else "short"
        values = [dollars(x) for x in c[2:]]
        if values[0] is None:
            continue
        row = {"input": values[0], "output": values[1], "cacheRead": values[2]}
        if len(values) >= 5 and values[3] is not None:
            row["cacheWrite5m"], row["cacheWrite1h"] = values[3], values[4]
        if part == "Standard":
            entry = models.setdefault(name, {"provider": "openai", "url": url, "date": today})
            if context == "short":
                entry["price"] = row
            else:
                entry["long"], entry["threshold"] = row, 272000
        elif context == "short":
            short, long = modes.setdefault(name, {}).get("fast", (None, None))
            modes[name]["fast"] = (row, long)
        else:
            short, _ = modes.setdefault(name, {}).get("fast", (None, None))
            modes[name]["fast"] = (short, row)
    # Modes as factors of the standard price; every price of a row must agree.
    for name, by_mode in modes.items():
        base = models.get(name, {}).get("price")
        if not base:
            continue
        for mode, (short, long) in by_mode.items():
            if mode == "batch":
                continue   # an agent never sends batches
            factors = {ratio(short[k], base[k]) for k in short if short[k] is not None and base.get(k)}
            factors.discard(None)
            spread = (max(factors) / min(factors)) if factors else 0
            if not factors or spread > 1.05:
                print("  OpenAI : mode %s de %s non proportionnel : %s" % (mode, name, sorted(factors)), file=sys.stderr)
                continue
            factor = round(ratio(short["input"], base["input"]), 4)
            has_long = bool(long and long.get("input") is not None)
            models[name].setdefault("modes", {})[mode] = [{"factor": factor, "long": has_long}]
    # Ultrafast for some models is a promotion that ends; the page gives the later price.
    m = re.search(r"Promotional Ultrafast pricing for (.*?) ends ([A-Z][a-z]+ \d+, \d{4}) \(Pacific time\)\. "
                  r"Starting ([A-Z][a-z]+ \d+), Ultrafast costs (\d+)× the Standard rate", text)
    if m:
        end = datetime.datetime.strptime(m.group(2), "%B %d, %Y").date()
        since = (end + datetime.timedelta(days=1)).isoformat() + "T08:00:00Z"   # midnight Pacific
        # "GPT-6.2 Astra and Sol": one version, several names.
        v = re.search(r"GPT-([\d.]+)", m.group(1)).group(1)
        listed = {"gpt-%s-%s" % (v, w.lower()) for w in re.findall(r"(Astra|Sol|Terra|Luna)", m.group(1))}
        for name in listed:
            steps = models.get(name, {}).get("modes", {}).get("ultrafast")
            if steps:
                steps.append({"since": since, "factor": float(m.group(4)), "long": steps[0]["long"]})
    return models


def openai_model(mid, text, today):
    """One model page: its standard text prices, and its long tier when the page says it."""
    status = re.search(r"^Status: (.*)$", text, re.M)
    def row(label):
        m = re.search(r"^\| %s \| \$([0-9.]+) \| 1M tokens \|$" % re.escape(label), text, re.M)
        return float(m.group(1)) if m else None
    price = {"input": row("Input"), "cacheRead": row("Cached input"), "output": row("Output")}
    if price["input"] is None or price["output"] is None:
        return None
    entry = {"provider": "openai", "url": (OPENAI_MODEL % mid).removesuffix(".md"), "date": today, "price": price}
    if status:
        entry["status"] = status.group(1).strip()
    m = re.search(r">272K input tokens are priced at (\d+(?:\.\d+)?)x input and (\d+(?:\.\d+)?)x output", text)
    if m:
        fi, fo = float(m.group(1)), float(m.group(2))
        entry["long"] = {"input": price["input"] * fi, "output": price["output"] * fo,
                         "cacheRead": price["cacheRead"] * fi if price["cacheRead"] is not None else None}
        entry["threshold"] = 272000
    return entry


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--pages", help="dossier des pages déjà téléchargées (sinon : en ligne, et gardées ici)")
    parser.add_argument("--date", default=datetime.date.today().isoformat())
    args = parser.parse_args()
    today = args.date
    out = {"checked": today, "sources": [ANTHROPIC.removesuffix(".md"), OPENAI.removesuffix(".md")], "models": {}}
    out["models"].update(anthropic(fetch(ANTHROPIC, args.pages), today))
    page = openai_page(fetch(OPENAI, args.pages), today)
    out["models"].update(page)
    missing = []
    for mid in [l.strip() for l in open(GPT_LIST) if l.strip() and not l.startswith("#")]:
        if mid in page:
            continue
        try:
            text = fetch(OPENAI_MODEL % mid, args.pages)
        except Exception as error:   # no page: not confirmed at the source
            text = None
        # An alias page (« The `gpt-5.6` alias routes requests to GPT-5.6 Sol »): the
        # model it routes to, with its modes and cache writes, from the pricing page.
        target = re.search(r"^Model ID: `([^`]+)`", text, re.M) if text else None
        if target and target.group(1) != mid and target.group(1) in out["models"] \
                and re.search(r"The `%s` alias routes requests to" % re.escape(mid), text):
            entry = json.loads(json.dumps(out["models"][target.group(1)]))
            entry["url"] = (OPENAI_MODEL % mid).removesuffix(".md")
            entry["aliasOf"] = target.group(1)
            out["models"][mid] = entry
            continue
        entry = openai_model(mid, text, today) if text else None
        if entry:
            out["models"][mid] = entry
        else:
            missing.append(mid)
    out["notConfirmed"] = sorted(missing)
    out["webSearch"] = {"anthropic": {"price": 0.01, "url": ANTHROPIC.removesuffix(".md"), "date": today},
                        "openai": {"price": 0.01, "url": OPENAI.removesuffix(".md"), "date": today}}
    out["regionOpenAI"] = {"releasedOnOrAfter": "2026-03-05", "factor": 1.1, "url": OPENAI.removesuffix(".md"), "date": today}
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1, sort_keys=True, ensure_ascii=False)
        f.write("\n")
    print("official.json : %d modèles confirmés, %d sans page officielle" % (len(out["models"]), len(missing)))
    for mid in missing:
        print("  non confirmé :", mid)


if __name__ == "__main__":
    main()
