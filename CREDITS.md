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

Les prix des modèles Claude viennent de la page publique d'Anthropic : [platform.claude.com/docs/en/about-claude/pricing](https://platform.claude.com/docs/en/about-claude/pricing).
