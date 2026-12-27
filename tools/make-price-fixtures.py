#!/usr/bin/env python3
"""Enregistre des extraits de models.dev et de LiteLLM dans Fixtures/prices/, pour les tests
(ils n'appellent jamais Internet). Les deux tables sont sous licence MIT (voir CREDITS.md).

    python3 tools/make-price-fixtures.py <api.json de models.dev> <table de LiteLLM> <date>

- models-dev.json : les fournisseurs anthropic, openai et deepseek, au format de models.dev,
  seulement les prix et la date de sortie de chaque modèle ;
- litellm.json : les entrées de LiteLLM d'Anthropic et d'OpenAI (sans les instantanés datés),
  seulement leurs prix.
Le fichier README.md du dossier dit d'où et de quand ils viennent.
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "Fixtures", "prices")
md, ll, day = json.load(open(sys.argv[1])), json.load(open(sys.argv[2])), sys.argv[3]
os.makedirs(OUT, exist_ok=True)
small = {}
for pid in ("anthropic", "openai", "deepseek"):
    p = md[pid]
    small[pid] = {"id": pid, "name": p.get("name"), "models": {
        k: {kk: v[kk] for kk in ("id", "name", "cost", "release_date") if kk in v} for k, v in p["models"].items()}}
json.dump(small, open(os.path.join(OUT, "models-dev.json"), "w"), indent=1, sort_keys=True)
lite = {}
for k, v in ll.items():
    if isinstance(v, dict) and v.get("litellm_provider") in ("anthropic", "openai") and v.get("mode") in ("chat", "responses") \
            and not re.search(r"-(\d{8}|\d{4}-\d{2}-\d{2})$", k):
        lite[k] = {kk: x for kk, x in v.items() if "cost" in kk or kk in ("litellm_provider", "mode")}
json.dump(lite, open(os.path.join(OUT, "litellm.json"), "w"), indent=1, sort_keys=True)
open(os.path.join(OUT, "README.md"), "w").write(
    "# Tables de prix enregistrées\n\n"
    "Extraits de https://models.dev/api.json et de "
    "https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json (licence MIT), "
    "téléchargés le %s par `tools/make-price-fixtures.py`. Les tests de prix les lisent à la place d'Internet.\n" % day)
print(len(small["anthropic"]["models"]), len(small["openai"]["models"]), len(small["deepseek"]["models"]), len(lite))
