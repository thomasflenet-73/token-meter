# Faux journaux de l'agent d'essai

L'agent d'essai n'existe pas : il sert seulement aux tests, pour prouver que deux lecteurs remplissent la même base sans mélanger leurs réponses (ticket 02). Son lecteur est `Sources/TokenMeterKit/TestAgentReader.swift`. Son format est inventé et différent de celui de Claude Code : une ligne JSON par tour, dans `sessions/<session>.jsonl`.

`python3 tools/make-test-agent.py` refait tout à l'octet près, et calcule `reference.json` sans le code de l'app.

| Piège | Où | Effet attendu |
| --- | --- | --- |
| Entrée qui comprend le cache | partout (`tokens.input` et `tokens.cached`) | L'entrée est stockée sans le cache ; le cache compte en lecture de cache. |
| Réflexion à part | `tokens.reasoning` | Gardée à part, jamais ajoutée au total : elle est déjà dans la sortie. |
| Coût annoncé par l'agent | `cost` | Gardé à côté du nôtre (`reportedCost`), jamais à sa place. Un tour sans `cost` n'en a pas. |
| Même identifiant de session qu'une session de Claude Code | `sessions/5eed0003-0000-4000-8000-000000000001.jsonl` | Deux sessions distinctes, une par agent. |
| Même projet qu'une session de Claude Code | `cwd` = `/Users/demo/Documents/Claude_Code/Agenda` | Le projet additionne les deux agents ; chaque réponse garde son agent. |
| Tour écrit deux fois | `t004` dans la première session | Une seule réponse, une ligne écartée comme doublon. |
| Modèle sans prix, mode sans prix | `demo-model-1`, et `mode: "flex"` | « Prix inconnu », jamais 0 $. |
| Tokens d'une forme inconnue, ligne cassée | `t099`, `t100` | Ni l'une ni l'autre ne compte ; les deux sont comptées à part comme non reconnues. |
| Ligne d'un autre type | `kind: "note"` | Ignorée sans bruit. |
| Près de minuit à Paris | `t110` (22:59:59.500Z le 24 novembre) et `t111` (23:00Z) | Le 24 et le 25 novembre. |
