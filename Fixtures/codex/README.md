# Faux journaux Codex

`Fixtures/codex/home/` imite un dossier `~/.codex` (ou `$CODEX_HOME`) : `sessions/AAAA/MM/JJ/rollout-<date>-<id>.jsonl` et `archived_sessions/` à plat, avec des copies compressées `.jsonl.zst`. Les lignes ont la forme de celles de Codex 0.180 (`session_meta`, `turn_context`, `event_msg` de type `token_count` et `thread_settings_applied`, `token_usage_record`, `compacted`). Tout le texte est inventé. `Fixtures/codex/reference.json` donne les totaux, calculés hors de l'app à partir des demandes elles-mêmes (pas en relisant les journaux), avec les prix de `tools/prices/official.json`. Rien ici ne s'écrit à la main : `python3 tools/make-codex-fixtures.py` refait tout (les fichiers `.zst` demandent l'outil `zstd`).

Les sessions ont des identifiants lisibles : `c0de<NNNN>-0000-4000-8000-<NNNN sur 12 chiffres>`, NNNN = numéro du cas.

## Ce qu'il y a dedans

- 18 fichiers, 15 sessions, 41 vraies demandes, 1 336 670 tokens, 0,162485 $ de coût connu, 5 réponses au prix inconnu, 3 lignes non reconnues, 1 session incomplète.
- Trois projets : `/Users/demo/Documents/Claude_Code/Agenda` (aussi travaillé par Claude Code dans `Fixtures/claude`), `/Users/demo/Documents/Claude_Code/Newsletter`, `/Users/demo/Projets/api`.
- Modèles : `gpt-5.6-luna`, `gpt-5.1-codex-mini` (celui des sessions de Codex du Mac de départ), `codex-auto-review` (sans prix), et un journal sans modèle.

## Cas spéciaux

| Cas | Session | Effet attendu |
| --- | --- | --- |
| 1. Relevés répétés à l'identique, même session dans `archived_sessions` | `c0de0001`, Agenda | 5 réponses. Trois relevés sont écrits deux fois (même total cumulé) : comptés une fois. La copie de `archived_sessions` n'ajoute rien. Un relevé sans `info` (seulement les limites) ne compte pas. |
| 2. Cache lu et écrit, réflexion ; copie compressée dans `archived_sessions` | `c0de0002`, Newsletter | 3 réponses. `input_tokens` comprend le cache lu (`cached_input_tokens`) et le cache écrit (`cache_write_input_tokens`) : les deux sont retirés de l'entrée. La réflexion est dans la sortie : montrée, jamais ajoutée. |
| 3. Une session mère et sa copie (fork) | `c0de0003` (mère, 4 demandes) et `c0de0004` (copie, 3 demandes à elle) | La copie recopie tout l'historique de la mère sous la date de la copie : rien de neuf. 7 réponses, pas 11 ; les demandes recopiées restent au jour de la mère (2026-11-10). |
| 4. Un sous-agent | `c0de0005` | 2 réponses à lui, marquées sous-agent. |
| 5. Un vieux journal seulement compressé | `c0de0006`, `archived_sessions/*.jsonl.zst` | 3 réponses, au 2026-10-14. |
| 6. Un journal et sa copie compressée dans le même dossier | `c0de0007` | Seule la copie claire est lue (Codex fait de même). 1 réponse. |
| 7. Un très vieux journal sans modèle | `c0de0008` (2025-09-10) | 2 réponses, modèle « Modèle inconnu », prix inconnu. |
| 8. Une session sans aucun relevé de tokens | `c0de0009`, Agenda | Session incomplète : aucune réponse, rien à 0 $ dans les pages, marquée `incomplete`. |
| 9. Les modes | `c0de000a`, Newsletter | `priority` (rapide), `flex`, `default`, un mode inconnu (`turbo`, prix inconnu), puis un réglage sans `service_tier` qui garde `turbo`. 6 réponses. |
| 10. Compactage | `c0de000b`, api | Un compactage à distance (`token_usage_record` puis `compacted`) compte à part ; un compactage local, déjà dans un relevé, ne compte pas deux fois. 4 réponses. |
| 11. Lignes difficiles | `c0de000c`, api | Un JSON coupé, un relevé sans date (ne compte pas, mais le total cumulé avance), un relevé illisible (`"input_tokens":"beaucoup"`), puis un relevé qui n'a que le total cumulé : la demande est la différence avec le dernier total lisible. 2 réponses, 3 lignes non reconnues. |
| 12. Un long prompt | `c0de000d`, Newsletter | Plus de 272 000 tokens d'entrée (cache compris) : toute la demande au tarif haut. |
| 13. Le modèle du Mac de départ, et un alias sans prix | `c0de000e`, Agenda | 2 réponses `gpt-5.1-codex-mini`, 1 réponse `codex-auto-review` au prix inconnu. |
| 14. Près de minuit à Paris | `c0de000f`, api | 22:59:59.500Z le 25 novembre (le 25 à Paris) et 23:00:00Z (le 26 à Paris). |

## Comparaison avec ccusage

`ccusage-20.1.4-daily.json` est la sortie de `ccusage codex daily --json --offline --timezone Europe/Paris` (ccusage 20.1.4, paquet du registre npm, lancé sans réseau) sur `home/`. Les tokens sont les mêmes jour par jour, sauf un cas ; les coûts diffèrent là où les règles diffèrent :

| Jour | Token Meter | ccusage | Pourquoi |
| --- | --- | --- | --- |
| 2026-11-20 | 17 650 tokens | 26 470 tokens | Cas 11. Après un relevé dont le total cumulé est illisible, ccusage repart de zéro et compte en entier le relevé suivant qui n'a que le total (18 170 au lieu de 9 350). Token Meter garde le dernier total lisible. Vérifié sur un journal minimal : sans la ligne illisible, ccusage donne aussi 17 650. |
| 2025-09-10 | 0 $ connu, 2 prix inconnus | 0,019388 $ | Cas 7. Sans modèle, ccusage compte au prix de `gpt-5` (`isFallback`) ; Token Meter dit « Prix inconnu ». |
| 2026-11-18 | 0,0068 $, 2 prix inconnus | 0,00864 $ | Cas 9. ccusage compte un mode qu'il ne connaît pas (`turbo`) au prix standard ; Token Meter dit « Prix inconnu ». Les modes rapide et flex donnent les mêmes coûts. |
| 2026-11-22 | 0,008575 $, 1 prix inconnu | 0,010015 $ | Cas 13. ccusage estime `codex-auto-review` ; Token Meter n'a pas de prix publié pour ce nom. |
| 2026-11-20 | 0,00202 $ | 0,003204 $ | Suite de l'écart de tokens ci-dessus. |

Total : 1 336 670 tokens contre 1 345 490 chez ccusage, 0,66 % d'écart, entièrement dû au cas 11.
