# Token Meter : règles de calcul et fonctionnement

Ce qui est vrai de l'app aujourd'hui. Une règle change ici en même temps que dans le code (`Sources/TokenMeterKit/Contract.swift`). Le moteur sait lire plusieurs agents ; l'app a deux lecteurs, Claude Code et Codex.

## Ce qui est une réponse (S-001)

- Seules les lignes `"type":"assistant"` avec un `message.usage` comptent. Les lignes dont `message.model` vaut `<synthetic>` ne comptent pas (messages fabriqués par Claude Code, sans appel). Une ligne illisible (JSON cassé) ne compte pas et ne bloque rien : elle est notée comme ligne non reconnue (voir plus bas).
- Clé : `"<message.id>|<requestId>"`. Le chemin d'une clé `line:` part du dossier `projects` de Claude Code, comme dans la version d'origine. Si l'un des deux manque : `"line:<chemin du journal>#<position de la ligne en octets>"`, jamais fusionnée.
- Le dédoublonnage est global, entre tous les journaux : une session reprise recopie des réponses d'une autre (vu sur de vrais journaux).
- Fusion de deux lignes de même clé : on garde les tokens, le `stop_reason`, la vitesse, la géo et le modèle de la ligne préférée. Préférée : celle qui a un `stop_reason` ; si les deux en ont un ou aucune n'en a, celle qui a le plus de tokens en sortie ; à égalité, celle déjà gardée. L'horodatage est le plus ancien des deux. La session, le `cwd` et `isSubagent` restent ceux de la première ligne lue.
- Session d'une réponse : le nom du journal sans `.jsonl` pour un journal principal ; le nom du dossier parent de `subagents/` pour un sous-agent (c'est l'identifiant de la session mère). Pas le champ `sessionId` de la ligne (une session reprise contient des lignes d'une autre session).
- Projet d'une session : le premier `cwd` du journal principal. Le `cwd` change souvent en cours de session : on ne s'en sert pas réponse par réponse.
- Journal : tout fichier `*.jsonl` sous le dossier des journaux, à la racine d'un dossier de projet (`<projet>/<session>.jsonl`) ou n'importe où sous `<projet>/<session>/subagents/`, sous-dossiers compris (Claude Code range les agents des workflows dans `subagents/workflows/<workflow>/`). Les autres fichiers (`.meta.json`, `.prefix.json`…) sont ignorés. Ces journaux de workflows portent des réponses que rien d'autre ne compte.
- Une ligne finale sans retour à la ligne n'est pas lue : Claude Code est peut-être en train de l'écrire. Elle sera lue au passage suivant.
- Une dernière ligne sans retour à la ligne n'est pas lue même si son JSON est complet. Quand `usage.cache_creation` (le détail 5 min / 1 h) manque, tout `cache_creation_input_tokens` compte en écriture 5 min. Une réponse recopiée va à la session qui porte sa date la plus ancienne ; à dates égales (une session reprise recopie les lignes telles quelles), elle dépend de l'ordre de lecture ; c'est accepté, car une reprise reste dans le même projet et aucun total n'en dépend. Une ligne sans horodatage lisible, ou sans modèle, ne compte pas et est notée comme ligne non reconnue.

## Ce que vaut une réponse (S-002, P-014)

### D'où viennent les prix

- **Une table livrée avec l'app** (`Sources/TokenMeterKit/BundledPrices.swift`, faite par `tools/make-prices.py`) : les prix de [models.dev](https://models.dev/api.json) pour neuf fournisseurs, ceux de [LiteLLM](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json) pour les modèles que models.dev n'a plus, puis, par-dessus, les prix **vérifiés sur les pages des éditeurs** (`tools/prices/official.json`, fait par `tools/official-prices.py` : l'adresse et le jour de la lecture sont notés pour chaque modèle). Sans connexion, l'app compte avec cette table.
- **Une fois par jour**, l'app télécharge `https://models.dev/api.json` ; si la table reçue est refusée ou n'arrive pas, elle essaie LiteLLM. Une requête nue : ni cookie, ni identifiant, ni paramètre, ni rien sur la personne ou sa consommation. Ses seuls en-têtes sont fixes, les mêmes sur chaque Mac : `User-Agent: TokenMeter`, `Accept-Language: en`, `Accept: application/json` (sans eux, le système ajouterait les langues de la personne). Après un échec, nouvel essai une heure plus tard. Les essais, la table gardée et les corrections vivent dans `Prices/`, à côté de la base (`prices.json`, `corrections.json`). La clé `prices.autoUpdate` des préférences (vraie par défaut) coupe la connexion ; le réglage qui l'affiche vient avec la page des prix.
- Les captures, l'auto-test et les tests n'ont pas de mise à jour : ils comptent avec la table livrée et ne vont jamais sur le réseau.

### Des prix datés

- Chaque modèle a une suite de prix datés. Le premier n'a pas de date : il vaut pour tous les jours d'avant.
- Quand une source change le prix d'un modèle par rapport à ce qu'elle disait la dernière fois, le nouveau prix vaut **à partir de minuit (heure du Mac) du jour où il est vu**. Les jours d'avant gardent leur prix.
- Un modèle qui n'avait aucun prix et en reçoit un le prend pour tous les jours, passés compris.
- Une source vue pour la première fois sur un modèle ne fait que noter ses prix : elle ne change rien ce jour-là (deux sources qui arrondissent différemment ne créent pas de faux changements, et models.dev ne remplace pas un prix vérifié à la source).
- Une nouvelle version de l'app apporte sa table, vérifiée à la source : ses prix différents valent à partir du jour où elle s'ouvre, même pour un modèle appris entre-temps par un rafraîchissement. Deux tables fabriquées le même jour se distinguent par leur heure de fabrication.
- Un id daté qu'une source apporte pour la première fois (`gpt-4o-2024-05-13`), alors que son modèle sans date a déjà un prix, garde le passé de ce modèle : son propre prix ne vaut qu'à partir du jour où il est vu.
- Une réponse se paie au prix de son moment : la base regroupe par créneau de 15 minutes, et chaque créneau prend le prix de son jour.

### Une table anormale est refusée

L'ancienne table reste, et le refus est gardé avec sa raison (pour la page des prix) quand la table reçue : est vide ou n'a aucun modèle lisible ; n'a plus Anthropic ou OpenAI ; a un prix négatif ou qui n'est pas un nombre ; a moins de la moitié des modèles déjà connus ; fait varier un prix d'un modèle de plus de dix fois, à la hausse ou à la baisse (entrée, écritures et lectures de cache, sortie, et le tarif des longs prompts ; un tarif long qui apparaît se compare au prix standard). Un seul modèle anormal fait refuser toute la table, chaque jour, tant que la source le dit : aucun nouveau prix n'arrive alors de cette source.

Une réponse qui n'est pas du JSON (une page d'erreur) ou qui pèse plus de 64 Mo compte comme une source qui n'a pas répondu : pas de refus gardé, nouvel essai une heure plus tard.

### Corrections à la main

Une correction donne le prix d'un modèle **pour tous les jours** et passe avant tout le reste, ses ids datés compris (une correction de `claude-haiku-4-5` vaut pour `claude-haiku-4-5-20251001`) ; nos règles (mode rapide, région, recherches web) s'appliquent encore par-dessus. Retirer la correction rend le prix de la table. Elles se font dans Réglages > Prix (« Corriger le prix… », « Revenir au prix d'origine ») et vivent dans `Prices/corrections.json` à côté de la base. Une correction donne les quatre prix (entrée, écriture du cache 5 minutes et 1 heure, lecture du cache, sortie) ; le tarif des longs prompts, quand le modèle en a un, reste celui de la table.

### Prix vérifiés à la source (lus le 2026-12-27)

En dollars par million de tokens. Claude : https://platform.claude.com/docs/en/about-claude/pricing. GPT : https://developers.openai.com/api/docs/pricing et la page de chaque modèle.

| Modèle (id) | Entrée | Écriture cache 5 min | Écriture cache 1 h | Lecture cache | Sortie |
| --- | --- | --- | --- | --- | --- |
| `claude-opus-5-6`, `claude-opus-5-5` | 4 | 5 | 8 | 0,20 | 20 |
| `claude-opus-5`, `claude-opus-4-8`, `claude-opus-4-7`, `claude-opus-4-6`, `claude-opus-4-5` | 5 | 6,25 | 10 | 0,50 | 25 |
| `claude-opus-4-1`, `claude-opus-4` | 15 | 18,75 | 30 | 1,50 | 75 |
| `claude-fable-5-2`, `claude-mythos-5-2` | 8 | 10 | 16 | 0,20 | 40 |
| `claude-fable-5-1`, `claude-mythos-5-1` | 10 | 12,50 | 20 | 0,25 | 50 |
| `claude-fable-5`, `claude-mythos-5` | 10 | 12,50 | 20 | 1 | 50 |
| `claude-sonnet-5-6`, `claude-sonnet-5-5` | 2 | 2,50 | 4 | 0,10 | 10 |
| `claude-sonnet-5` | 2 | 2,50 | 4 | 0,20 | 10 |
| `claude-sonnet-4-6`, `claude-sonnet-4-5`, `claude-sonnet-4` | 3 | 3,75 | 6 | 0,30 | 15 |
| `claude-haiku-5-5`, prompt de 100 000 tokens ou moins | 0,10 | 0,125 | 0,20 | 0,01 | 0,50 |
| `claude-haiku-5-5`, prompt de plus de 100 000 tokens | 0,50 | 0,625 | 1 | 0,05 | 2,50 |
| `claude-haiku-4-5` | 1 | 1,25 | 2 | 0,10 | 5 |
| `gpt-5.6-luna`, prompt de 272 000 tokens ou moins | 0,20 | 0,25 | 0,50 | 0,02 | 1,20 |
| `gpt-5.6-luna`, prompt de plus de 272 000 tokens | 0,40 | 0,50 | 1 | 0,04 | 1,80 |
| `gpt-5.1-codex-mini` (arrêté par OpenAI) | 0,25 | 0,25 | 0,25 | 0,025 | 2 |

`tools/prices/official.json` en tient 80 (tous les Claude et les GPT de la page d'OpenAI). Non confirmés à la source, donc pris chez models.dev ou LiteLLM : `gpt-5-chat`, `gpt-5.5-cyber`, `gpt-daybreak-blue-latest`, `gpt-daybreak-red-latest`. Le prix des Sonnet 4 et 4.5 au-delà de 200 000 tokens de prompt n'est plus sur la page d'Anthropic : il n'est pas appliqué.

### Nos règles par-dessus la table

- Coût = (entrée × prix entrée + écriture 5 min × prix 5 min + écriture 1 h × prix 1 h + lecture × prix lecture + sortie × prix sortie) / 1 000 000 + recherches web × prix d'une recherche.
- Un id est cherché tel quel ; s'il est absent et finit par une date (`-AAAAMMJJ` ou `-AAAA-MM-JJ`), on le cherche sans la date. Un id daté que models.dev liste à part prend le prix vérifié de l'id sans date. Un alias (`gpt-5.6`, qui renvoie à `gpt-5.6-sol` selon sa page) a les prix et les modes du modèle vers lequel il renvoie. Sinon : prix inconnu (`nil`), jamais 0 $.
- **Écritures de cache** : models.dev ne donne qu'une écriture. Chez Anthropic, l'écriture 5 min vaut 1,25 fois l'entrée et l'écriture 1 h deux fois l'entrée quand la source ne les donne pas. Ailleurs, une écriture absente vaut l'entrée, et une lecture absente vaut l'entrée. Chez OpenAI, l'écriture de 30 min va dans « 5 min » et celle de 12 h dans « 1 h ».
- **Paliers de prompt** : prompt = entrée + écritures et lectures de cache (sortie exclue). Au-delà du seuil (100 000 pour Haiku 5.5, 272 000 pour les GPT qui en ont un, celui de la source pour les autres), toute la réponse passe au tarif haut.
- **Mode rapide de Claude** (`speed: "fast"`) sur `claude-opus-5-6`, `claude-opus-5-5`, `claude-opus-5`, `claude-fable-5-2` et `claude-mythos-5-2` : tous les prix par token doublent. Sur un autre modèle Claude, la vitesse ne change rien (la page n'en donne pas de prix).
- **Modes d'OpenAI** : rapide × 2, économique (`flex`) × 0,5, `ultrafast` × 3 puis × 6 à partir du 2027-03-01 à 8 h UTC, sur les modèles où la page les donne. Un mode sans prix publié, ou un mode sans prix pour les longs prompts quand le prompt est long : prix inconnu.
- **Région** (`inference_geo: "us"`) : tous les prix par token × 1,1 sur les modèles où l'éditeur le dit (chez Anthropic, à partir d'Opus 4.6 et Sonnet 4.6 ; chez OpenAI, les modèles sortis à partir du 2026-03-05 ; un modèle d'OpenAI dont la date de sortie n'est pas connue ne paie pas le supplément). Les recherches web ne changent pas.
- **DeepSeek** : models.dev donne le prix hors pointe. En semaine de 1 h à 4 h et de 6 h à 10 h UTC, tout coûte le double (https://api-docs.deepseek.com/quick_start/pricing, lu le 2026-12-27). Les jours fériés chinois, qui sont hors pointe, ne sont pas connus : ils comptent comme des jours de semaine.
- **Recherches web** : 0,01 $ chez Anthropic et chez OpenAI. Ailleurs, prix inconnu, pour la seule réponse qui a cherché : les totaux de la base séparent les réponses avec et sans recherche, sinon une recherche sans prix cacherait le coût de ses voisines.
- Les multiplicateurs s'ajoutent : mode rapide et région ensemble font × 2 × 1,1.
- Une réponse au prix inconnu compte dans les réponses, les tokens et les recherches web, jamais dans le coût.
- Le coût n'est jamais stocké : il se calcule au moment de la question, à partir des tokens bruts et de la table du moment.
- Ces règles (modes, région, recherches web, heures de DeepSeek) ne sont pas datées : une nouvelle version de l'app qui change un facteur le change aussi pour les jours passés. Les prix, eux, sont datés.

## Plusieurs agents (P-011)

- Chaque agent a son lecteur, qui suit la même interface (`AgentReader`) : où il cherche, la forme de ses fichiers, comment il les lit, la précision de ses chiffres, et ce qu'il n'a pas compris. Le moteur ne connaît aucun format de fichier.
- Trois formes de sources sont prévues : des journaux qui ne font que grandir (Claude Code, Codex), une base SQLite tenue par l'agent, un fichier réécrit en entier dont les compteurs ne font qu'augmenter. Seule la première est lue aujourd'hui ; chaque journal garde un curseur libre pour les deux autres.
- Précision d'un agent, gardée sur chaque réponse : exacte, par session (le total d'une session est juste, son partage par jour non), incomplète (des réponses manquent aux journaux), illisible (l'agent garde ses chiffres en ligne).
- Une source peut contenir plusieurs sessions (la base d'un agent) : chaque session nommée par ses réponses a sa ligne, et son projet vient du premier `cwd` de ses réponses.
- Chaque réponse garde son agent, sa machine (`local` pour ce Mac), son fournisseur, son mode de service, ses tokens de réflexion et, si l'agent l'annonce, son coût annoncé. La clé d'une réponse est unique dans toute la base : celle de Claude Code est inchangée, celle d'un autre agent commence par son identifiant (`test-agent:…`). Deux agents ne mélangent jamais leurs réponses, ni leurs sessions.
- Entrée : toujours l'entrée sans le cache. Un agent qui compte le cache dans l'entrée voit son lecteur le retirer avant d'écrire.
- Réflexion : montrée à part, jamais ajoutée au total des tokens ni au coût, car elle est déjà comptée dans la sortie. Claude Code ne la distingue pas : 0.
- Mode de service : standard et rapide ont un prix ; un autre mode donne un prix inconnu, jamais 0 $.
- Palier des longues demandes : décidé au moment des totaux, pas à la lecture (fonction SQL `tm_long_prompt`, seuil par modèle dans la table des prix). Un nouveau seuil s'applique donc à tout l'historique sans relire les journaux.
- Ligne non reconnue : une ligne qui porte des tokens que le lecteur ne sait pas lire (JSON cassé, forme inconnue, sans modèle, sans date). Elle ne compte pas, ne bloque rien, et est gardée (journal, position, agent, raison) pour être montrée plus tard. Chaque journal et chaque réponse garde aussi la version du lecteur qui l'a lu.
- Doublons : chaque ligne lue qui donne une réponse est gardée (journal, position, clé). Un journal réécrit ne retire une réponse que si plus aucune ligne d'aucun journal ne la donne.
- Couper un agent : ses réponses sortent de tous les totaux, sans rien effacer. Ses journaux ne sont plus lus ni marqués absents. Le remettre fait revenir ses réponses aussitôt, puis lit ce qui a été écrit entre-temps. La coupure est gardée dans la base et dans un fichier à côté d'elle (`<base>.agents.json`), que ni « Tout effacer » ni une restauration ne touchent : à chaque ouverture d'une base (nouvelle, restaurée, réparée), le moteur lui redonne les coupures de ce fichier. Un agent coupé le reste donc après un effacement, fini ou repris au lancement, et après la restauration d'une copie faite quand il était lu. Ce qui a été lu avant la coupure reste, même si le journal disparaît ensuite ; seule une réponse écrite puis effacée pendant la coupure n'est jamais comptée.

## Un agent a changé la forme de ses journaux (P-017)

- Une réponse de Claude Code sans `message.usage` (une ligne `"type":"assistant"` dont `message` est un objet, modèle autre que `<synthetic>`) est une ligne non reconnue, raison `no usage` : c'est la forme qu'aurait un `usage` renommé ou déplacé. Sur les journaux de ce Mac le 2026-12-28 : aucune.
- Des compteurs renommés ne sont pas une réponse de 0 token. Claude Code : un `usage` qui n'a aucun des quatre compteurs connus (`input_tokens`, `output_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens`) est une ligne non reconnue, raison `unknown usage`. Codex : un relevé sans `input_tokens` ni `output_tokens` et avec une clé inconnue n'est pas un relevé ; un relevé qui n'a que `total_tokens` en reste un (Codex l'écrit quand son contexte est plein). Sur ce Mac le 2026-12-28 : aucune réponse Claude sans compteur connu.
- Bandeau, premier signe : un jour où un agent a au moins 10 lignes non reconnues, et où elles font au moins 2 % de ses lignes à tokens de ce jour (réponses comptées plus lignes non reconnues). Pourquoi : des lignes cassées existent en temps normal (une fin de fichier en cours d'écriture, un texte coupé), une ou deux par jour au plus ; sur ce Mac il n'y en a aucune. Dix lignes et 2 % ne se voient pas par hasard, et un changement de format en donne des centaines dès le premier jour. Une ligne sans date prend la date de la dernière réponse avant elle dans le même journal, sinon la date de modification du journal : un vieux journal réécrit aujourd'hui ne met pas ses lignes au jour présent.
- Le changement doit durer encore : le dernier jour actif de l'agent (réponses ou lignes non reconnues) a des lignes non reconnues. On remonte de là les jours qui se suivent et en ont aussi ; un jour au moins de cette série passe le seuil. Un mauvais jour suivi de jours sains ne prévient plus. La date du bandeau est la première ligne non reconnue de cette série (un changement tard le soir touche d'abord le lendemain).
- Second signe, les relevés ont disparu : les 5 sessions les plus récentes d'un agent sont toutes incomplètes (aucun relevé de tokens) et les 5 sessions juste avant elles en avaient toutes. Une habitude mêlée (des sessions `codex exec` sans relevé entre des sessions avec) ne prévient pas. Seul Codex marque des sessions incomplètes. Un agent qui n'a jamais eu de relevé ne prévient pas : les sessions de `codex exec` sur ce Mac n'en ont aucun. La date est la dernière modification de la plus ancienne des sessions sans relevé qui se suivent jusqu’à aujourd’hui. Claude Code n'a pas ce signe : un journal sans réponse y est normal (jusqu'à 11 de suite sur ce Mac).
- Une phrase par agent touché, quel que soit l'agent choisi dans le filtre. Un agent coupé ne prévient jamais. Le bandeau disparaît quand les lignes sont relues et comprises (un lecteur corrigé), et après « Tout effacer », qui efface les lignes non reconnues avec la base. Il ne se ferme pas à la main : il dit une chose vraie tant qu'elle l'est. Son bouton ouvre la page Agents sur l'agent touché, ou sur tous les agents s'il y en a plusieurs.
- Le détail d'un agent montre la même phrase, le nombre de ses lignes non reconnues et, pour le second signe, le nombre de sessions sans relevé.

## Relire après un nouveau lecteur (P-017)

- Chaque lecteur a un numéro de version (`readerVersion`), gardé sur chaque journal et chaque réponse. Quand il augmente, chaque journal lu par une version plus ancienne est relu en entier, une seule fois : ce qu'il avait donné est retiré et remplacé dans la même transaction, comme pour un journal réécrit. Les autres journaux, et ceux des autres agents, ne sont pas relus.
- Une relecture coupée (l'app quittée, une écriture ratée) ne garde rien de la moitié faite : le journal garde son ancienne version et ses anciennes réponses, et sera relu au passage suivant. Rien n'est perdu ni compté deux fois.
- Une réponse relue par une version plus récente donne ses tokens, sa précision et sa version, au lieu de la fusion habituelle. Sauf une copie partielle (sans `stop_reason`) face à une copie finale déjà gardée : la copie finale peut venir d'un journal effacé, qu'on ne relira jamais, et elle reste. La date reste toujours la plus ancienne des copies, et la session suit cette date (une copie de session Codex garde les dates de sa mère).
- Le 2026-12-28 les deux lecteurs passent en version 2 (compteurs renommés) : au premier lancement, tous les journaux sont relus une fois, environ 5 s sur ce Mac.
- Ce qui ne peut plus être relu reste : les réponses d'un journal que l'agent a effacé, celles importées de Compteur (`reader_version` 0), celles d'une sauvegarde restaurée dont le journal n'existe plus.

## Vitesse et légèreté (P-018, chapitre 7)

- Une première lecture de 4 Go en moins de 10 s, soit 0,4 Go/s, et des chiffres en moins d'une seconde au lancement suivant. L'auto-test le vérifie à chaque fois sur 300 Mo de faux journaux écrits dans `/tmp` ; `tools/speed.sh` le fait sur 4 Go, et `tools/speed.sh --real` sur les vrais journaux de ce Mac, lus sans rien écrire. Un échec de peu (à moins de 20 % du seuil) est relancé une fois avant d'être cru. Le 2026-12-28 : 4 Go en 3,7 s (1,1 Go/s), les vrais journaux à la même vitesse, lancement suivant en 0,3 et 0,4 s. Les faux journaux viennent d'être écrits : ils sont déjà en mémoire, la mesure compte le processeur plus que le disque.
- Aucun journal ne change de date de modification. Sur les vrais journaux, un journal qui a grandi pendant la lecture est une session en cours ; seul un journal à la date nouvelle et sans octet de plus serait une faute.
- Au repos, fenêtre fermée : moins de 150 Mo de mémoire (l'empreinte que montre le Moniteur d'activité) et moins de 1 % d'un processeur en moyenne. `tools/measure-rest.py` relève les deux chaque minute pendant 24 heures ; le repos commence 10 minutes après le lancement, le temps de lire ce qui ne l'a pas encore été. Le verdict demande au moins 8 heures de Mac éveillé et une dernière ligne `end:` : sans elle, la mesure s'est arrêtée avant la fin.
- Sans fenêtre ouverte, les pages ne sont pas recalculées après chaque nouvelle réponse, mais toutes les 5 minutes, pour le widget. Les journaux sont lus comme toujours. Quand une fenêtre revient, les pages se recalculent si des réponses sont arrivées entre-temps ou si le dernier calcul a plus de 5 minutes. Pourquoi : pendant qu'un agent écrit, ces recalculs coûtaient 2 à 30 % d'un processeur par minute, la lecture elle-même environ 0,6 %.

## Où Claude Code écrit

- Les dossiers de `CLAUDE_CONFIG_DIR` (séparés par des virgules) quand elle est réglée, puis toujours `~/.config/claude` et `~/.claude`. ccusage oublie ces deux-là quand la variable est réglée ; Token Meter les garde, pour les sessions écrites avant ou par un autre profil. Une réponse présente dans deux dossiers ne compte qu'une fois. Dans chaque dossier, les journaux sont sous `projects/`. Un dossier absent est surveillé quand même : s'il apparaît pendant que l'app tourne, il est lu aussitôt, même quand aucun journal n'existait à l'ouverture (« Le premier lancement »). Un dossier qui apparaît sous forme de lien symbolique n'est vu qu'à la prochaine ouverture. Deux chemins qui mènent au même dossier ne sont lus qu'une fois.
- Une app ouverte depuis le Finder ne reçoit pas les variables du terminal. Si `CLAUDE_CONFIG_DIR` manque, Token Meter la demande au shell de connexion une fois au démarrage, avec 3 secondes au plus pour répondre ; sans réponse, il garde les dossiers habituels et arrête ce shell. Un programme que le shell laisse tourner en fond ne fait pas perdre la réponse.

## Le premier lancement (P-020)

Avant toute lecture, Token Meter compte les fichiers de journaux de chaque agent, sans les ouvrir (`LogEngine.survey`). S'il trouve une session, la feuille « Bienvenue dans Token Meter » s'ouvre une fois sur la fenêtre, pendant que les chiffres se remplissent derrière. La fermer, de n'importe quelle façon, la marque comme lue (préférence `welcome.seen`). Démarré à la connexion, sans fenêtre, Token Meter attend la première fenêtre ouverte pour la montrer.

Sans aucun journal, l'écran « Aucun agent trouvé sur ce Mac » remplace chaque page : il donne les dossiers regardés, de quoi en choisir un et de quoi réessayer. Les dossiers restent surveillés, même ceux qui n'existent pas encore : le premier journal fait apparaître les chiffres sans relancer l'app. Les journaux d'un agent coupé comptent aussi comme un premier journal : l'écran part, puisque ce Mac a un agent. Aucune sauvegarde du jour ne se fait avant ce premier journal : rien n'a changé depuis la dernière.

## Les agents que Token Meter ne lit pas (P-020)

L'accueil, l'écran sans agent et Réglages > Agents nomment ceux qui sont installés, avec la raison, pour que personne ne prenne leur absence pour un zéro. La raison change d'un agent à l'autre, et vient de la lecture, le 2027-01-01, d'outils libres qui lisent ces agents (CodeBurn, tokscale) et des pages des éditeurs :

| Agent | Raison affichée | Ce qu'on sait |
| --- | --- | --- |
| Cursor | Ses nombres de tokens restent sur les serveurs de Cursor | Les compteurs écrits sur le Mac sont absents ou à zéro |
| Warp | Il écrit un total par conversation, pas les tokens de chaque réponse | Impossible de dater ces tokens, ni de leur donner un prix juste |
| Kiro | Il compte des crédits, pas des tokens | |
| Devin | Token Meter ne sait pas encore le lire | Sa base locale a des chiffres : un lecteur est possible |
| Windsurf | Token Meter ne sait pas encore le lire | Rien de précis trouvé |
| Amp | Ses versions récentes gardent leurs conversations en ligne | Déduit : d'anciennes conversations restent sur le Mac |

Un agent est « installé » quand son app est dans un dossier Applications ou que sa commande est à sa place habituelle (`UnreadableAgent.places`), jamais d'après son dossier de réglages : d'autres outils écrivent dans `~/.cursor`, et ce dossier survit à l'agent.

## Codex (P-012)

- Dossiers : ceux de `CODEX_HOME` (séparés par des virgules) quand la variable est réglée, sinon `~/.codex`. Dans chacun, `sessions/AAAA/MM/JJ/` et `archived_sessions/`. Comme pour `CLAUDE_CONFIG_DIR`, une app ouverte depuis le Finder demande `CODEX_HOME` au shell de connexion. Les fichiers sont ouverts en lecture seule.
- Un journal (`rollout-<date>-<id>.jsonl`) est une session ; son identifiant est l'UUID à la fin du nom, son projet le `cwd` de sa première ligne `session_meta`, même quand la session n'a aucune réponse.
- Une réponse est un relevé de tokens nouveau : une ligne `event_msg` de type `token_count` avec `info`. `last_token_usage` est la demande, `total_token_usage` le total cumulé de la session. Un relevé dont le total cumulé n'a pas bougé répète le précédent : il ne compte pas. Un relevé sans `last_token_usage` compte la différence avec le dernier total lisible. Un relevé sans `info` (les limites seules) n'est pas une réponse.
- Entrée : `input_tokens` comprend le cache lu (`cached_input_tokens`) et le cache écrit (`cache_write_input_tokens`, ou l'ancien `cache_creation_input_tokens`) ; les deux sont retirés. Le cache écrit compte au tarif d'écriture « 5 min » : le journal ne dit pas sa durée. La réflexion (`reasoning_output_tokens`) est dans la sortie : montrée, jamais ajoutée.
- Modèle : celui du dernier `turn_context` au-dessus du relevé. Sans modèle (vieux journaux), « Modèle inconnu », donc « Prix inconnu » (ccusage, lui, compte au prix de `gpt-5`). `codex-auto-review` n'a pas de prix publié : « Prix inconnu ».
- Mode : celui du dernier `thread_settings_applied`. `priority` et `fast` donnent « fast », `flex` et `ultrafast` gardent leur nom, `default` et `standard` sont le prix standard, un réglage sans `service_tier` garde le mode d'avant, un mode inconnu est gardé tel quel et donne « Prix inconnu ». Le `config.toml` n'est pas lu.
- Fournisseur : `model_provider` de `session_meta`, `openai` sinon.
- Copies : la clé d'une réponse est faite du total cumulé et de la demande (`codex:<total>/<demande>`), jamais du fichier ni de la date. Une session copiée (fork, sous-agent qui reçoit l'historique de sa mère) recopie les relevés de sa mère avec les mêmes clés : ils comptent une fois, au jour le plus ancien et dans la session qui porte ce jour, quel que soit l'ordre de lecture. Ses propres demandes ont de nouveaux totaux : elles comptent. Le même journal dans `sessions` et `archived_sessions`, ou en clair et compressé, donne les mêmes clés : une fois. Une copie `.jsonl.zst` posée à côté de sa copie claire n'est pas lue.
- Compactage : un compactage à distance (`token_usage_record` dont un `compacted` cite le `response_id`) est une réponse à part (`codex:response:<id>`), sauf si un relevé entre les deux l'a déjà compté (compactage local).
- Journaux compressés (`.jsonl.zst`) : décompressés par morceaux par le décodeur officiel de Zstandard, embarqué (`Sources/CZstd`). Un tel fichier est fini : il est relu en entier seulement s'il change, et sa dernière ligne compte même sans retour à la ligne. Un fichier coupé ou abîmé n'est pas lu du tout et est signalé comme illisible.
- Mémoire : un journal Codex se lit par morceaux comme un journal de Claude Code, mais le lecteur se souvient d'une ligne à l'autre (session, projet, modèle, mode, dernier total, compactages en attente). Cette mémoire est gardée en JSON dans le curseur du journal ; si elle ne se relit pas, le journal est relu depuis le début, sans rien compter deux fois.
- Session incomplète : un journal sans aucun relevé de tokens (comme ceux de `codex exec` sur ce Mac) marque sa session `incomplete` (format 4). Elle n'a aucune réponse : elle n'apparaît dans aucun total, aucune page, jamais à 0 $. `AgentStatus.incompleteSessions` la compte pour l'écran de la précision (ticket 08).
- Lignes non reconnues : un JSON coupé qui parle de tokens, un relevé sans date, des compteurs illisibles. Un relevé sans date ne compte pas, mais son total cumulé sert de base au suivant (comme ccusage). Après des compteurs illisibles, le dernier total lisible reste la base (ccusage, lui, repart de zéro).

## Base

- Format 4 (le format 3 ajoute les tables `imports` et `machines` et la colonne `responses.import_id` ; le format 4 ajoute `sessions.precision`, `incomplete` pour une session Codex sans relevé). Chaque changement de format est une étape de la liste `migrations` de `Database.swift`, faite dans une transaction ; avant la première étape, une copie de la base est posée dans `Backups/` (`TokenMeter-before-format<n>.sqlite`, n le format visé). Ajouter un lecteur à une base existante ne relit pas les journaux des autres agents. Une étape qui échoue laisse la base telle qu'elle était.
- Une base du premier format (avant le format 2) est mise de côté sous le même nom suivi de `.format1`, une nouvelle se remplit depuis les journaux, puis l'ancienne est importée comme une base de Compteur : les jours que Claude Code a effacés depuis reviennent. Une base d'un format plus récent n'est jamais touchée.

## Sauvegardes et réparation (P-015)

- Une fois par jour, après une lecture des journaux, la base est copiée dans `Backups/` à côté d'elle (`TokenMeter-AAAA-MM-JJ.sqlite`). La copie passe par la sauvegarde de SQLite, depuis une connexion en lecture seule : la lecture des journaux et l'affichage continuent pendant ce temps. Elle s'écrit d'abord sous un nom provisoire, est contrôlée (`quick_check`), puis prend son nom d'un seul coup : une copie coupée en plein milieu ne remplace jamais une bonne copie. Les 7 dernières sont gardées.
- Une copie n'est pas faite si la base a moins de 90 % des réponses de la dernière copie : une base vidée par erreur ne chasse pas les bonnes copies.
- Au lancement, et quand une lecture tombe sur une base abîmée, la base est contrôlée. Abîmée, elle est gardée à côté (`.damaged`) et remplacée par la plus récente copie saine, puis complétée depuis les journaux. Compte aussi comme abîmée, quand une copie saine existe : une base vide (0 octet) ou absente, même si son fichier `-wal` est encore là, ou dont le numéro de format a été effacé (0 alors que ses tables sont là, négatif, ou plus de 1000). La copie remise en place a ses index refaits (`REINDEX`) : le contrôle rapide de SQLite ne les compare pas aux tables. Si la lecture retombe sur une avarie juste après une réparation, la suivante attend le prochain changement d'un journal : jamais de boucle. Sans copie saine, elle est refaite depuis les journaux, et les jours que les agents ont déjà effacés manquent. Le remplacement passe par un fichier `.restoring`, et sans copie l'avis attend dans un fichier `.repair-notice` : coupé en plein milieu, le remplacement se termine au lancement suivant et l'avis n'est pas perdu.
- Une seule ouverture ou réparation à la fois : les pages qui demandent des totaux pendant ce temps attendent qu'elle soit finie, puis lisent la nouvelle base. Après une réparation, la copie remise en place est complétée tout de suite et les pages se mettent à jour.
- Une copie coupée par un arrêt brutal (`.partial`) est effacée à la copie suivante ou au lancement suivant, dès qu'elle a plus d'une minute.
- Un bandeau, au-dessus de chaque page, dit ce qui s'est passé et le jour de la copie, jusqu'à ce qu'on clique sur OK.

## Réglages > Données (P-026)

- **Sauvegarder maintenant** refait la copie du jour avec ce que la base contient à l'instant, sous les mêmes règles (contrôlée, la règle des 90 % comprise).
- **Restaurer** remet une sauvegarde à la place de la base. La base du moment est d'abord copiée dans `Backups/` (`TokenMeter-before-restore-<date>-<heure>.sqlite`, « Avant une restauration » suivi de la date et l'heure ; les trois dernières sont gardées, plus celle qui a le plus de réponses : essayer plusieurs sauvegardes de suite ne fait donc jamais perdre la base de départ) : la restaurer défait la restauration. Si cette copie ne peut pas se faire (disque plein, base d'un format plus récent…) alors que la base contient quelque chose, la restauration s'arrête et rien ne change. Seule une base illisible ou vide est mise de côté (`.damaged`), comme pour une réparation ; dans ce cas la copie du jour n'est pas refaite, elle peut être le dernier bon état de cette base. Le remplacement passe par le fichier `.restoring` : coupé en plein milieu, il se termine au lancement suivant. Puis les journaux sont relus depuis le jour restauré, et la copie du jour est refaite avec la base restaurée (sinon la règle des 90 % bloquerait les copies suivantes). Une sauvegarde illisible ou d'un format inconnu est refusée et la base ne change pas.
- **Tout effacer** efface la base et ses fichiers (`-wal`, `-shm`, `.damaged`, `.format1`, `.restoring`, `.repair-notice`), ses sauvegardes et les prix gardés dans `Prices/` (table téléchargée et corrections), et les erreurs retenues pour « Signaler un problème ». Rien d'autre : jamais un journal d'agent, jamais la base de Compteur ni un autre fichier du dossier. Les réglages restent (agents coupés, dossiers choisis, accent, mode discret). Avant, la confirmation dit combien de jours seront perdus pour de bon : les jours qui ont au moins une réponse qu'aucun journal présent sur le Mac ne redonne (journaux effacés par l'agent, ou réponses importées de Compteur). Annuler est le bouton par défaut : Retour comme Échap ferment la confirmation sans rien faire, le bouton qui efface n'a pas de touche (de même pour la confirmation de Restaurer). Un marqueur `<base>.erasing` est écrit d'abord ; il n'est retiré que quand tous les fichiers ont disparu. Un arrêt au milieu, ou un fichier qui n'a pas pu être effacé, laisse le marqueur : le lancement suivant finit l'effacement avant d'écrire quoi que ce soit (et referme une lecture de l'ancienne base ouverte entre-temps), puis relit les journaux comme un premier lancement ; sans aucun journal sur le Mac, il le finit quand même tout de suite et les pages se relisent, vides. Si l'effacement n'a pas pu commencer (disque plein), rien n'a été effacé et le message le dit. Si un fichier ne peut pas être supprimé, le message le nomme ; tant qu'il reste, chaque lancement réessaie et un bandeau au-dessus des pages le nomme, avec « Afficher dans le Finder ». Si Restaurer ou Tout effacer échoue, le moteur repart quand même avec ce qui est en place.
- **Importer l'historique de Compteur** n'apparaît que si une base de Compteur existe à son emplacement habituel. L'onglet dit le dernier import fait.
- **La garde** : un test, l'auto-test ou une série de captures ne peut ouvrir, sauvegarder, restaurer, effacer ni importer une base hors d'un dossier temporaire (`/tmp`, `/private/tmp`, le dossier temporaire du système). La vraie base n'est jamais touchée par un essai.

## Réglages > Agents (P-026)

- Chaque agent se coupe ou se remet (son historique reste). « Changer de dossier… » donne un dossier choisi qui **remplace** les dossiers trouvés pour cet agent (pas en plus) ; pour Claude Code, le dossier `projects` à l'intérieur est pris s'il existe (on peut choisir `~/.claude` ou `~/.claude/projects`), pour Codex `sessions` et `archived_sessions`. « Revenir aux dossiers d'origine » rend les dossiers trouvés. Changer de dossier ne compte rien deux fois (même clé de réponse) et ne perd rien (l'historique reste, même si le nouveau dossier est vide). Le choix est gardé dans les préférences (`agents.folder.<agent>`).
- Sans aucun journal pour aucun agent (un dossier choisi vide, par exemple), le moteur le dit et ne surveille pas le dossier : remettre un dossier avec des journaux, ou relancer l'app, les fait lire.

## Filtre par agent et page Agents (P-022, P-023)

- Filtre : il n'apparaît (barre d'outils de la fenêtre, menu Présentation > Agent) que si au moins deux agents non coupés ont des réponses. Sur un agent, toutes les pages (Vue d'ensemble, Activité, Projets, Modèles, « Mes habitudes ») ne comptent que ses réponses ; les chiffres de chaque agent s'additionnent exactement à ceux de « Tous les agents », figure par figure. Le filtre se fait en mémoire sur les données déjà chargées : rien n'est relu. Son choix tient d'une page à l'autre, pas d'un lancement à l'autre. Il est grisé sur la page Agents.
- Ce qui ne suit jamais le filtre : la page Agents, les couleurs des modèles, l'axe des barres du détail d'un agent, Réglages > Prix, le dossier parent affiché devant un projet `api`, le widget.
- Ce qui suit le filtre : la carte d'Activité (ses niveaux sont recalculés sur les jours du seul agent choisi), les dates de première et dernière utilisation d'un projet, ses sessions.
- Un projet ou un jour travaillé par deux agents est un seul projet, un seul jour actif. Une session appartient à un seul agent.
- Raccourcis : ⌃⌥⌘0 tous les agents, ⌃⌥⌘1 Claude Code, ⌃⌥⌘2 Codex. Chaque agent qu'un lecteur sait lire a son entrée fixe dans le menu ; elle ne fait rien quand l'agent n'a pas de réponse ou est coupé.
- Page Agents : une ligne par agent qui a au moins une session ou une réponse, coupés compris (en dernier). Colonnes : coût, tokens, réponses, sessions, part, précision, dernier jour lu. Tri par défaut : coût, puis tokens.
- Sessions d'une période : celles qui ont au moins un jour dans la période. Un agent sans aucun relevé montre toutes ses sessions, même celles sans réponse.
- Part : part du coût connu de la période, parmi les agents non coupés ; les réponses sans prix n'y entrent pas. La colonne disparaît quand moins de deux agents ont une part.
- Un agent qui a des sessions mais aucun relevé (Codex sur le Mac de départ : des sessions sans relevé de tokens) affiche « Inconnu » pour le coût, les tokens et les réponses, jamais 0 $. Un agent dont toutes les réponses sont sans prix affiche « Prix inconnu ».
- Précision affichée : celle du lecteur, abaissée à « Incomplet » dès qu'une session de l'agent n'a aucun relevé. « Pas encore vérifié » à côté d'un agent dont le lecteur n'a jamais été contrôlé sur de vrais journaux avec relevés (Codex aujourd'hui).
- Dernier jour lu : le dernier jour où l'agent a une réponse ; sans aucune réponse, le jour où son journal le plus récent a changé (jamais après aujourd'hui).
- Un agent coupé : « Coupé », grisé, hors des totaux et de la part ; si le filtre était sur lui, il revient à tous les agents.
- L'en-tête de la page compte les agents non coupés.

## D'où vient ce chiffre ? (P-025)

- Un clic sur un montant en dollars ouvre le panneau, sur les cinq pages : chiffres, listes, tableaux, barres des graphiques, et la petite carte de Vue d'ensemble quand la mesure est Dollars. Sur la grande carte d'Activité, un clic ouvre toujours le détail du jour, dont les montants se cliquent. Les bulles de survol ne se cliquent pas, leur barre oui. ⌘I (menu Présentation) explique le montant principal de la page, sans la souris.
- `AmountScope` dit quel montant : ses jours, son projet, son modèle ou fournisseur, son agent, son heure ou son jour de la semaine. Le panneau relit dans la base les réponses de ce montant, une par une, avec les mêmes règles que les pages (jour au fuseau du Mac, agents coupés dehors, prix du jour de la réponse).
- Une réponse prend le prix du début de son quart d'heure, comme dans les totaux, pour que les deux tombent juste.
- Les dix réponses les plus chères sont listées ; les autres font une seule ligne. Les centimes de chaque liste sont répartis au plus grand reste (`Cents.split`) : la somme des lignes affichées est le montant cliqué, au centime. Un montant de moins d'un demi-centime s'écrit « < 0,01 $ ».
- Prix appliqués : une ligne par modèle et par prix (jour, mode, longue demande, région, heures de pointe), avec tokens × prix = coût, d'où vient le prix et sa date.
- Une moyenne (jours les plus actifs, moyenne par jour actif) montre en grand la moyenne cliquée, puis la somme et le nombre de jours qui la divise.
- Doublons : le nombre de lignes de journal en plus de la première pour chaque réponse. Leurs tokens ne sont pas gardés : seul leur nombre est donné. Un relevé de Codex écrit une seconde fois à l'identique (même usage, même total de session) compte comme une ligne en plus de sa réponse, et n'y change rien. Un journal archivé ou compressé par l'agent ne fait pas de doublons : ses lignes à l'ancienne place ne comptent plus.
- Coût annoncé par un agent : montré à côté du nôtre, pour les mêmes réponses, jamais à sa place. Aucun des deux agents lus aujourd'hui n'en annonce.
- Une réponse est nommée par sa date, son projet, son modèle et le début de sa session, jamais par ce qu'elle dit (la base ne le garde pas). En mode discret, le projet est « Projet 1 ».
- Un modèle affiche « Prix inconnu » quand aucune de ses réponses n'a de prix, comme un agent. S'il n'en manque qu'une partie, son coût connu s'affiche, et le panneau dit combien de réponses n'y sont pas.

## Annoncer une nouvelle version (P-031)

- Une fois par jour, l'app lit `version.json` sur GitHub (dépôt `homebrew-apps`) : 24 heures après la dernière lecture réussie, une heure après un essai manqué. La requête est celle des prix : nue, avec des en-têtes fixes, rien sur la personne. L'interrupteur est dans Réglages > Général (`updates.autoCheck`, allumé par défaut).
- Le nom du compte GitHub est à un seul endroit, `ReleaseSource.account`. Tant qu'il est vide, l'app ne demande rien et ne montre ni bandeau, ni interrupteur, ni éléments de menu.
- Les numéros se comparent nombre par nombre : 1.10 vient après 1.9, et 1.0 vaut 1. Une phrase de plus de 240 caractères est laissée de côté (sans phrase française, l'anglaise s'affiche). Un fichier sans numéro, sans date, sans phrase anglaise utilisable, ou de plus de 64 Ko, est refusé en silence. La forme du fichier est dans `CLAUDE.md`.
- Le bandeau dit la version, ce qui change en une phrase, et montre la commande. Son bouton copie une phrase à donner à son agent de code, avec l'adresse du guide `INSTALL.md` : la plupart des gens n'ouvrent jamais le Terminal. La commande et la phrase sont écrites dans l'app, jamais lues sur le réseau ; le menu Token Meter copie l'une ou l'autre.
- « Ignorer cette version » retire le bandeau jusqu'à une version plus récente ; Réglages > Général garde le bouton pour l'agent. Sans connexion, aucun message ; une version déjà connue reste annoncée.

## Signaler un problème (P-035)

- Aide > Signaler un problème… (⇧⌘R) montre un texte, puis le copie. Rien n'est envoyé, même après un plantage.
- « Ouvrir GitHub » ouvre dans le navigateur un nouveau message public (« issue ») du dépôt `token-meter`, vide : la personne y colle le texte elle-même, rien n'est mis dans l'adresse. Le projet est public, et la plupart des gens ne connaissent pas son auteur : aucun texte ne suppose le contraire.
- Le texte contient : la version de Token Meter et celle de macOS ; chaque agent (trouvé, coupé, sans journaux, forme des journaux changée) ; les trois dernières erreurs ; le dernier plantage. Aucun nombre de tokens, de réponses ni de dollars, mode discret ou non.
- Une erreur est retenue par sa date, ce que l'app faisait et son code, jamais par la phrase de macOS, qui nomme des fichiers. La même erreur répétée ne compte qu'une fois, à sa dernière date.
- Le dernier plantage vient des rapports que macOS garde sur le Mac, s'il a moins de 30 jours : date, version, sorte, et cinq noms de fonctions au plus (les nôtres, sinon celles de macOS).
- Avant d'être montré, le texte des erreurs et des plantages perd les chemins (jusqu'à la fin de la ligne : rien ne dit où un chemin s'arrête) et les adresses e-mail. Celui des erreurs perd aussi les noms de projets et du compte ; pas les noms de fonctions, qu'un nom de projet courant rendrait illisibles.

## Mode discret (P-027)

- Menu Présentation > Mode discret (⇧⌘D), ou le signe « Mode discret » en bas de la barre latérale pour l'enlever. Gardé d'un lancement à l'autre. « Mode discret » s'écrit aussi sous le nom de la page, dans la barre de titre : le signe reste visible quand la barre latérale est masquée.
- Chaque projet devient « Projet n », n suivant l'ordre de première utilisation (puis le chemin) : le plus ancien est le 1. Un numéro ne change pas tant que le mode reste allumé, quelle que soit la période, le tri ou la page, et d'un lancement à l'autre (les numéros sont gardés dans les préférences, `discreet.numbers`, sous une empreinte SHA-256 du chemin et jamais sous le chemin : « Tout effacer » ne touche pas aux préférences, et un chemin donne le nom du projet) ; un projet apparu ensuite prend le numéro suivant. Éteindre le mode oublie les numéros ; le rallumer renumérote depuis le début.
- En mode discret, le panneau « Changer de dossier… » s'ouvre sur le dossier personnel : le dossier d'un agent montrerait le chemin de chaque projet.
- Aucun nom ni chemin de projet ne reste visible : pages, détail d'un projet et d'un jour, Mes habitudes, bulles d'aide, textes lus par VoiceOver, titres de fenêtre, onglet Agents (les dossiers lus y sont cachés). Le parent d'un nom partagé (« Clients ») disparaît aussi.

## Import de Compteur (P-016)

- La base de Compteur n'est ouverte qu'en lecture seule, le temps d'en faire une copie ; l'import lit la copie. Il ajoute les réponses que les journaux n'ont plus (même clé que la lecture des journaux : une réponse déjà là n'est jamais comptée deux fois, et la valeur lue dans un journal présent l'emporte). Importer deux fois n'ajoute rien.
- Les réponses du serveur (journaux dont le nom commence par `@`) vont sur la machine `serveur`, nommée « Serveur ». Leurs projets gardent le nom que Compteur leur donnait, avec `serveur:` devant ; les dossiers que Compteur numérotait `-2` à `-99` sont regroupés sous le même projet.
- Une réponse importée n'a pas de ligne de journal (`reader_version` 0, `import_id` renseigné) : quand un journal est réécrit, ses réponses lues sont retirées puis relues, mais une réponse importée n'est jamais retirée.
- Les prix ne sont pas importés : une réponse importée est chiffrée avec la table des prix de Token Meter, comme les autres.

## Formats (glossaire)

Tout chiffre affiché passe par `Formats` (ne jamais comparer à une chaîne tapée à la main dans un test : appeler `Formats`). Espace insécable (U+00A0) avant `$` et avant l'unité, espace fine insécable (U+202F) entre les milliers comme en fr_FR, séparateur de milliers et virgule décimale du français (`1 234,56 $`). Tokens : chiffre exact jusqu'à 9 999 (`8 450 tokens`), puis `12,3 k tokens`, puis `1,2 M tokens` à partir d'un million. Réponses : `0 réponse`, `1 réponse`, `2 réponses`. Dates : `mardi 3 novembre 2026`, et `mardi 1er décembre 2026` pour le premier du mois, mois `janv. févr. mars avr. mai juin juil. août sept. oct. nov. déc.`, jours `lun. mar. mer. jeu. ven. sam. dim.`.

## Jour, fuseau et « aujourd'hui »

Un jour est une `DayKey` dans le fuseau du Mac. Les snapshots et l'auto-test fixent le fuseau à Paris et aujourd'hui au 2026-12-01 (`tools/env.sh`).

## Périodes, habitudes et pages

- Vue d'ensemble en périodes glissantes : 24 dernières heures à la seconde (rechargées toutes les 5 minutes), 7 et 30 derniers jours. Ailleurs, une période finit aujourd'hui et le compte (« 12 mois » = 365 jours, comme la carte).
- Un même choix de période (7 jours, 30 jours par défaut, 12 mois, Tout) pour Projets, Modèles et « Mes habitudes ». Il est sur la ligne de titre de ce qu'il change : sur Activité, il ne change pas la carte.
- Graphiques : barres par jour jusqu'à 30 jours, par semaine (depuis lundi) au-delà.
- Un id de modèle daté est rangé avec son modèle. La part d'un modèle est sa part du coût connu.
- Le nombre de sessions d'un projet sur une période se lit entre la première et la dernière réponse de chaque session.
- Heures : somme sur la période. Jours de la semaine : moyenne par jour actif. La nuit du passage à l'heure d'hiver, les deux « 2 h » vont dans la barre 2 h.
- Série en cours : jours d'affilée jusqu'à aujourd'hui, ou jusqu'à hier quand aujourd'hui n'a pas encore de réponse. À égalité, la plus longue série est la plus récente. Les jours après aujourd'hui ne comptent pas.

## La hiérarchie d'une page

- Chaque page ouvre sur **un seul gros chiffre** (`PageHeader`, 44 points) : sa période en petit au-dessus, son détail en gris dessous. Aucun autre chiffre de la page ne s'en approche.
- Ce chiffre est **le total du dessin d'à côté, sur la même période** : les barres, les carrés ou la liste de la même carte. `PageFigureTests` le vérifie. Un chiffre sans son dessin, ou un dessin sans son total, ne dit pas ce qu'il compte.
- Les autres chiffres restent visibles, plus petits (`FigureBlock` : `.page`, `.card`, `.mark`). Ranger une page ne veut pas dire la vider : les pages ne sont pas des widgets, elles gardent leurs cartes et leurs informations. Trois maquettes dépouillées ont été refusées le 2027-01-01.
- Une période s'écrit une fois : au-dessus du chiffre, ou à côté du titre du groupe de cartes (`SectionHeader`), pas sur chaque carte.
- Dans une liste ou un tableau, le nom, le montant et sa barre se lisent d'abord et se touchent ; tokens, réponses, sessions et dates suivent, en gris.
- La couleur est pour ce qui compte : barres, carrés, pastilles de modèles et d'agents. Pas d'icône colorée à côté d'un chiffre.
- Ce que l'app et les widgets dessinent tous les deux (barre de part, légende de la carte, « Un carré par jour ») est dans `SharedMarks.swift`, une seule fois.
- Barres : sur Projets, la longueur se compare au projet le plus cher ; sur Agents et Modèles, c'est la part du total, écrite à côté.

## Couleurs, graphique et tableau de Modèles

- Un segment par modèle : jamais de regroupement en « Autres », même au quinzième. La bulle passe sur deux colonnes au-delà de 8 modèles.
- Une couleur par modèle, choisie le 2026-12-31 devant trois palettes. Des nuances d'une même couleur par famille ont été essayées deux fois et écartées : les versions d'un même modèle se distinguent moins bien.
- Seize couleurs (`UsagePalette.models`), dans l'ordre où les modèles ont été vus la première fois (`SeenModels`, gardé dans la préférence `models.seen`). Un modèle garde la sienne quels que soient la période, le filtre ou les coûts. Au dix-septième, les couleurs recommencent. Une réponse sans nom de modèle est grise.
- Une couleur par agent (`UsagePalette.agents`), pastille carrée ; un modèle a une pastille ronde. Le nom est toujours écrit à côté.
- Le tableau est regroupé par fournisseur (`ModelProvider`, d'après l'identifiant du modèle), avec le coût et la part de chacun, même quand il n'y en a qu'un. Un fournisseur inconnu va dans « Autres fournisseurs » ; ses modèles y gardent chacun leur ligne.
- La couleur de l'app est la framboise (`ThemeStore.defaultID`). La carte de chaleur la garde quel que soit l'accent choisi. Aucun thème ne porte le nom d'une marque d'agent.

## Le widget et l'ouverture à la connexion (P-002, P-003, S-025 à S-027)

- Le widget est une extension rangée dans l'app (`Contents/PlugIns/TokenMeterWidget.appex`), sans certificat. Il montre toujours tous les agents et suit le mode discret. Il ne lit ni les journaux ni la base : l'app lui écrit `~/Library/Application Support/Token Meter/Widget/widget.json`, le seul dossier que son bac à sable ouvre, en lecture (`Bundle/Widget.entitlements`). Le même chemin est écrit dans `WidgetSnapshot.sharedFile` : changer les deux ensemble.
- Trois widgets dans la galerie (`WidgetCard`), chacun pour une seule question, avec un seul gros chiffre, en taille moyenne et en grande. **Carte de chaleur** : le coût des 13 dernières semaines (12 en taille moyenne), la semaine en cours comprise, et un carré par jour avec sa légende ; le chiffre est toujours la somme des carrés affichés. Une première version montrait les 24 dernières heures au-dessus de la carte : on ne voyait pas le lien entre les deux. **Projets** : les 30 derniers jours et les trois projets les plus chers, chacun avec sa part du total. **Jour par jour** : aujourd'hui et les 14 derniers jours, de minuit à minuit, pour que le chiffre soit celui de la barre en couleur ; il repart donc de zéro à minuit, contrairement aux 24 dernières heures. Les widgets arrondissent au dollar à partir de 10 $ (`Formats.roundDollars`).
- macOS limite les mises à jour d'un widget : l'app en demande une au plus toutes les 10 minutes, et seulement si un chiffre change ; le widget relit seul toutes les 15 minutes. Un fichier de plus de 30 minutes affiche « À jour à 14:10 ». Exception : passer en mode discret, ou en sortir, redessine le widget tout de suite.
- Fermer la fenêtre ne quitte pas l'app : elle sort du Dock et continue de lire les journaux et de nourrir le widget. ⌘Q la quitte.
- **Ouverture à la connexion** : un fichier de lancement classique, `~/Library/LaunchAgents/org.tokenmeter.app.login.plist` (`LoginAgent`), posé et retiré par l'interrupteur de Réglages > Général. La méthode d'Apple (`SMAppService`) a été essayée et écartée le 2026-12-31 : sans certificat, macOS garde l'empreinte de la version inscrite et refuse de lancer la suivante (« Launch Constraint Violation »), même inscrite de nouveau. Le fichier désigne le programme par son chemin et a tenu deux mises à jour de suite. Coupé par la personne dans Réglages Système, le réglage le dit.
- Ce fichier lance `TokenMeter --login`, qui ouvre l'app sans fenêtre (`--fond`) comme le ferait le Finder, puis s'arrête (`LoginRelay`). Il n'y a donc jamais deux Token Meter, et couper le réglage ne ferme pas l'app. Si l'app a changé de place, le fichier est corrigé à l'ouverture suivante ; ouvrir une deuxième copie ne prend pas la place de la première. Quand le réglage est coché, macOS ne rouvre pas l'app de son côté (« Rouvrir les fenêtres »), sinon elle reviendrait avec sa fenêtre.
- Ouverte à la connexion, l'app crée sa fenêtre transparente et la ferme aussitôt (`FirstWindowCloser`). Demander à SwiftUI de ne pas la créer (`.suppressed`) a été écarté : ouvrir ensuite l'app à la main n'affichait rien.
- Signature : `build.sh` donne à l'app et au widget une identité faite de leur seul nom (`designated => identifier …`), sinon macOS les reconnaîtrait à leur contenu exact, qui change à chaque version.
- Après une mise à jour, macOS garde l'ancien widget en mémoire tant qu'il ne l'arrête pas de lui-même. `build.sh` l'arrête (`pkill -x TokenMeterWidget`), et macOS relance le nouveau.
- Point d'entrée du widget : lié avec le `main` de Swift, il plante au chargement et la galerie l'ignore sans rien dire. Il faut `-e _NSExtensionMain` à l'édition des liens (`Package.swift`).

## Défauts connus, acceptés

- Une réponse importée de Compteur sans identifiant (clé `line:` faite du journal et de la position) compte deux fois si son journal est encore là, est réécrit, et que la ligne change de place : la réponse importée n'est jamais retirée, et la relecture lui donne une autre clé. Quelques réponses ont une telle clé dans la base qui a servi aux essais du ticket 04, et Claude Code ne réécrit presque jamais un journal.
- Quand une même session a des réponses sur ce Mac et sur le serveur, son projet est celui du journal de ce Mac, quel que soit l'ordre de la lecture et de l'import : les totaux par jour sont justes, mais les totaux par projet peuvent différer de ceux de Compteur pour ces réponses (10 dans la base des essais du ticket 04).
- Une base effacée à la main dans le Finder, à côté de sauvegardes saines, est reprise depuis la dernière. Pour repartir de rien, il faut « Tout effacer », qui efface aussi les sauvegardes.
- Le nombre de sessions d'un projet peut en compter une de trop si une réponse est datée après aujourd'hui. Les coûts, tokens et réponses ne sont pas touchés.
- Codex : deux sessions sans lien dont un relevé a exactement le même total cumulé et la même demande (six compteurs égaux) ne comptent qu'une fois. Une copie qui garde les dates de sa mère (même seconde) reçoit les réponses recopiées si elle est lue avant elle, comme une reprise de Claude Code ; les totaux n'en dépendent pas.
- Codex reste « Pas encore vérifié » : ses règles viennent du code de Codex et de ccusage, et ses totaux n'ont été comparés que sur de faux journaux, faute d'un vrai journal avec des relevés.
- Une nouvelle version d'un lecteur qui change la clé d'une réponse compte deux fois une réponse dont l'ancienne clé venait d'un journal effacé depuis : la réponse gardée n'est jamais retirée, et la relecture lui donne une autre clé. La version 2 ne change aucune clé.
- Sans autorisation d'enregistrement d'écran, les captures rendent la barre latérale et le segment choisi en blanc : c'est la capture de secours, pas l'app. Pour ces zones, regarder l'app elle-même.
- Avertissement AppKit « reentrant operation in its NSTableView delegate » pendant les captures, quand le détail d'un projet s'ouvre par programme.
- Carte d'Activité : le chiffre compte 365 jours, et la carte dessine des semaines entières. Sa première colonne peut donc montrer jusqu'à six jours de plus, hors du total.
- Captures `palette-vueEnsemble` : les cinq agents et quinze modèles inventés n'alimentent pas la carte des 12 semaines, dont le montant est alors plus petit que celui des 30 jours. C'est la capture, pas l'app.
