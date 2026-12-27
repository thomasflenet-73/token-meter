# Crédits

Token Meter est sous licence MIT (voir `LICENSE`). Il s'appuie sur le travail des projets ci-dessous.

## Le gabarit de départ

**BAMA**, de Dave Ebbelaar, sous licence MIT. L'organisation du projet (paquet Swift sans projet Xcode, scripts de fabrication, de captures et d'auto-test, règles de mise en page) vient de ce gabarit. Sa licence, reproduite telle quelle comme elle le demande :

```
MIT License

Copyright (c) 2026 Dave Ebbelaar

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Les règles de lecture des journaux

**ccusage** ([github.com/ryoppippi/ccusage](https://github.com/ryoppippi/ccusage)), de ryoppippi, sous licence MIT. Les règles de lecture des journaux de Claude Code s’en inspirent : une réponse comptée une seule fois par la paire `message.id` et `requestId`, la ligne finale préférée au brouillon, les journaux des sous-agents comptés avec leur session, le coût recalculé à partir des tokens au prix de l'API. Token Meter les a réécrites en Swift et vérifiées sur ses faux journaux (`Fixtures/`) ; aucun code de ccusage n'est copié.

Quand Token Meter lira d'autres agents (Codex, Copilot, OpenCode, Gemini…), chaque projet dont il reprend des règles ou des fichiers d'essai sera ajouté ici, avec sa licence vérifiée à ce moment-là.

## Les prix

Les prix vérifiés à la source viennent des pages publiques des éditeurs, relevées par `tools/official-prices.py` et notées avec leur adresse et leur date dans `tools/prices/official.json` : [platform.claude.com/docs/en/about-claude/pricing](https://platform.claude.com/docs/en/about-claude/pricing) pour Claude, [developers.openai.com/api/docs/pricing](https://developers.openai.com/api/docs/pricing) pour les GPT, [api-docs.deepseek.com/quick_start/pricing](https://api-docs.deepseek.com/quick_start/pricing) pour les heures de pointe de DeepSeek.

**models.dev** ([github.com/sst/models.dev](https://github.com/sst/models.dev)), sous licence MIT (« Copyright (c) 2025 models.dev », licence vérifiée le 2026-12-27). Sa table `https://models.dev/api.json` est la première source des prix : l'app la télécharge une fois par jour, une copie de neuf fournisseurs est livrée dans `Sources/TokenMeterKit/BundledPrices.swift`, et un extrait sert aux tests (`Fixtures/prices/models-dev.json`).

**LiteLLM** ([github.com/BerriAI/litellm](https://github.com/BerriAI/litellm)), de Berri AI, sous licence MIT pour tout ce qui n'est pas dans son dossier `enterprise/` (« Copyright (c) 2023 Berri AI », licence vérifiée le 2026-12-27). Son fichier `model_prices_and_context_window.json` est la seconde source : il complète models.dev pour les modèles que celui-ci n'a plus, et sert quand models.dev ne répond pas ou envoie une table refusée. Un extrait sert aux tests (`Fixtures/prices/litellm.json`).

Les deux licences MIT demandent de garder leur avis de droit d'auteur avec les copies : les voici, avec le texte de la licence MIT reproduit plus haut pour BAMA, identique pour les deux.
