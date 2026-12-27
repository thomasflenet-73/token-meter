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

Pour Codex, les règles de lecture de ccusage 20.1.4 (`rust/adapters/codex`) ont aussi servi : relevés répétés, total cumulé, sessions copiées, compactages, modes de service. Les faux journaux de Codex (`Fixtures/codex/`) reprennent les pièges de ses fichiers d'essai, réécrits à la main ; sa sortie sur ces faux journaux est gardée pour comparaison (`Fixtures/codex/ccusage-20.1.4-daily.json`). Aucun code n'est copié.

**Codex** ([github.com/openai/codex](https://github.com/openai/codex)), d'OpenAI, sous licence Apache 2.0. Son code dit la forme de ses journaux et ce que comptent ses compteurs (le cache lu et écrit compris dans l'entrée, la réflexion dans la sortie). Token Meter le lit pour établir ses règles ; aucun code n'est copié.

Quand Token Meter lira d'autres agents (Copilot, OpenCode, Gemini…), chaque projet dont il reprend des règles ou des fichiers d'essai sera ajouté ici, avec sa licence vérifiée à ce moment-là.

## Le décodeur Zstandard

**Zstandard** ([github.com/facebook/zstd](https://github.com/facebook/zstd)), de Meta, version 1.6.0. Son décodeur est embarqué dans l'app (`Sources/CZstd/`, décodage seul, sans changement) pour lire les journaux compressés de Codex. Zstandard est proposé sous licence BSD ou GPLv2 au choix : Token Meter prend la BSD, reproduite telle quelle comme elle le demande :

```
BSD License

For Zstandard software

Copyright (c) Meta Platforms, Inc. and affiliates. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

 * Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

 * Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

 * Neither the name Facebook, nor Meta, nor the names of its contributors may
   be used to endorse or promote products derived from this software without
   specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## Les prix

Les prix vérifiés à la source viennent des pages publiques des éditeurs, relevées par `tools/official-prices.py` et notées avec leur adresse et leur date dans `tools/prices/official.json` : [platform.claude.com/docs/en/about-claude/pricing](https://platform.claude.com/docs/en/about-claude/pricing) pour Claude, [developers.openai.com/api/docs/pricing](https://developers.openai.com/api/docs/pricing) pour les GPT, [api-docs.deepseek.com/quick_start/pricing](https://api-docs.deepseek.com/quick_start/pricing) pour les heures de pointe de DeepSeek.

**models.dev** ([github.com/sst/models.dev](https://github.com/sst/models.dev)), sous licence MIT (« Copyright (c) 2025 models.dev », licence vérifiée le 2026-12-27). Sa table `https://models.dev/api.json` est la première source des prix : l'app la télécharge une fois par jour, une copie de neuf fournisseurs est livrée dans `Sources/TokenMeterKit/BundledPrices.swift`, et un extrait sert aux tests (`Fixtures/prices/models-dev.json`).

**LiteLLM** ([github.com/BerriAI/litellm](https://github.com/BerriAI/litellm)), de Berri AI, sous licence MIT pour tout ce qui n'est pas dans son dossier `enterprise/` (« Copyright (c) 2023 Berri AI », licence vérifiée le 2026-12-27). Son fichier `model_prices_and_context_window.json` est la seconde source : il complète models.dev pour les modèles que celui-ci n'a plus, et sert quand models.dev ne répond pas ou envoie une table refusée. Un extrait sert aux tests (`Fixtures/prices/litellm.json`).

Les deux licences MIT demandent de garder leur avis de droit d'auteur avec les copies : les voici, avec le texte de la licence MIT reproduit plus haut pour BAMA, identique pour les deux.
