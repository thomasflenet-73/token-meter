# Token Meter : règles de calcul et fonctionnement

Ce qui est vrai de l'app aujourd'hui. Une règle change ici en même temps que dans le code (`Sources/TokenMeterKit/Contract.swift`). Le moteur sait lire plusieurs agents ; pour l'instant, seul Claude Code a un lecteur dans l'app.

## Ce qui est une réponse (S-001)

- Seules les lignes `"type":"assistant"` avec un `message.usage` comptent. Les lignes dont `message.model` vaut `<synthetic>` ne comptent pas (messages fabriqués par Claude Code, sans appel). Une ligne illisible (JSON cassé) ne compte pas et ne bloque rien : elle est notée comme ligne non reconnue (voir plus bas).
- Clé : `"<message.id>|<requestId>"`. Le chemin d'une clé `line:` part du dossier `projects` de Claude Code, comme dans la version d'origine. Si l'un des deux manque : `"line:<chemin du journal>#<position de la ligne en octets>"`, jamais fusionnée.
- Le dédoublonnage est global, entre tous les journaux : une session reprise recopie des réponses d'une autre (vu sur de vrais journaux).
- Fusion de deux lignes de même clé : on garde les tokens, le `stop_reason`, la vitesse, la géo et le modèle de la ligne préférée. Préférée : celle qui a un `stop_reason` ; si les deux en ont un ou aucune n'en a, celle qui a le plus de tokens en sortie ; à égalité, celle déjà gardée. L'horodatage est le plus ancien des deux. La session, le `cwd` et `isSubagent` restent ceux de la première ligne lue.
- Session d'une réponse : le nom du journal sans `.jsonl` pour un journal principal ; le nom du dossier parent de `subagents/` pour un sous-agent (c'est l'identifiant de la session mère). Pas le champ `sessionId` de la ligne (une session reprise contient des lignes d'une autre session).
- Projet d'une session : le premier `cwd` du journal principal. Le `cwd` change souvent en cours de session : on ne s'en sert pas réponse par réponse.
- Journal : tout fichier `*.jsonl` sous le dossier des journaux, à la racine d'un dossier de projet (`<projet>/<session>.jsonl`) ou n'importe où sous `<projet>/<session>/subagents/`, sous-dossiers compris (Claude Code range les agents des workflows dans `subagents/workflows/<workflow>/`). Les autres fichiers (`.meta.json`, `.prefix.json`…) sont ignorés. Ces journaux de workflows portent des réponses que rien d'autre ne compte.
- Une ligne finale sans retour à la ligne n'est pas lue : Claude Code est peut-être en train de l'écrire. Elle sera lue au passage suivant.
- Une dernière ligne sans retour à la ligne n'est pas lue même si son JSON est complet. Quand `usage.cache_creation` (le détail 5 min / 1 h) manque, tout `cache_creation_input_tokens` compte en écriture 5 min. La session d'une réponse recopiée dans une session reprise dépend de l'ordre de lecture ; c'est accepté, car une reprise reste dans le même projet et aucun total n'en dépend. Une ligne sans horodatage lisible, ou sans modèle, ne compte pas et est notée comme ligne non reconnue.

## Ce que vaut une réponse (S-002)

Prix vérifiés le 2026-12-01 sur https://platform.claude.com/docs/en/about-claude/pricing, en dollars par million de tokens. **Il y manque Opus 5.6 et Sonnet 5.6** : leurs réponses sont au prix inconnu, jusqu'à la table des prix tenue à jour.

| Modèle (id exact) | Entrée | Écriture cache 5 min | Écriture cache 1 h | Lecture cache | Sortie |
| --- | --- | --- | --- | --- | --- |
| `claude-opus-5-5` | 4 | 5 | 8 | 0,20 | 20 |
| `claude-opus-5` | 5 | 6,25 | 10 | 0,50 | 25 |
| `claude-opus-4-8` | 5 | 6,25 | 10 | 0,50 | 25 |
| `claude-fable-5-2` | 8 | 10 | 16 | 0,20 | 40 |
| `claude-fable-5-1` | 10 | 12,50 | 20 | 0,25 | 50 |
| `claude-fable-5` | 10 | 12,50 | 20 | 1 | 50 |
| `claude-sonnet-5-5` | 2 | 2,50 | 4 | 0,10 | 10 |
| `claude-sonnet-5` | 2 | 2,50 | 4 | 0,20 | 10 |
| `claude-haiku-5-5`, prompt de 100 000 tokens ou moins | 0,10 | 0,125 | 0,20 | 0,01 | 0,50 |
| `claude-haiku-5-5`, prompt de plus de 100 000 tokens | 0,50 | 0,625 | 1 | 0,05 | 2,50 |
| `claude-haiku-4-5-20251001` | 1 | 1,25 | 2 | 0,10 | 5 |

- Coût = (entrée × prix entrée + écriture 5 min × prix 5 min + écriture 1 h × prix 1 h + lecture × prix lecture + sortie × prix sortie) / 1 000 000 + recherches web × 0,01 $.
- Un id est cherché tel quel ; s'il est absent et finit par une date `-AAAAMMJJ`, on le cherche sans la date. Sinon : prix inconnu (`nil`), jamais 0 $.
- Palier Haiku 5.5 : prompt = entrée + écritures de cache + lectures de cache (sortie exclue). Au-delà de 100 000, toute la réponse passe au tarif haut.
- Mode rapide (`speed: "fast"`) sur `claude-opus-5-5`, `claude-opus-5` et `claude-fable-5-2` : tous les prix par token doublent (entrée, sortie et cache, car les multiplicateurs de cache s'appliquent sur le prix rapide). Sur un autre modèle, la vitesse ne change rien.
- `inference_geo: "us"` : tous les prix par token × 1,1, sauf pour `claude-haiku-4-5-…`. Les recherches web ne changent pas.
- Mode rapide et géo us ensemble : les deux multiplicateurs s'appliquent (× 2 × 1,1).
- Une réponse au prix inconnu compte dans les réponses, les tokens et les recherches web, jamais dans le coût.
- Le coût n'est jamais stocké : il se calcule au moment de la question, à partir des tokens bruts.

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
- Couper un agent : ses réponses sortent de tous les totaux, sans rien effacer. Ses journaux ne sont plus lus ni marqués absents. Le remettre fait revenir ses réponses aussitôt, puis lit ce qui a été écrit entre-temps. Ce qui a été lu avant la coupure reste, même si le journal disparaît ensuite ; seule une réponse écrite puis effacée pendant la coupure n'est jamais comptée.

## Où Claude Code écrit

- Les dossiers de `CLAUDE_CONFIG_DIR` (séparés par des virgules) quand elle est réglée, puis toujours `~/.config/claude` et `~/.claude`. ccusage oublie ces deux-là quand la variable est réglée ; Token Meter les garde, pour les sessions écrites avant ou par un autre profil. Une réponse présente dans deux dossiers ne compte qu'une fois. Dans chaque dossier, les journaux sont sous `projects/`. Un dossier absent est surveillé quand même : s'il apparaît pendant que l'app tourne, il est lu aussitôt, pourvu qu'un autre dossier de l'agent ait déjà des journaux. Quand aucun journal n'existe à l'ouverture, l'app le dit et attend « Réessayer » ou la prochaine ouverture. Un dossier qui apparaît sous forme de lien symbolique n'est vu qu'à la prochaine ouverture. Deux chemins qui mènent au même dossier ne sont lus qu'une fois.
- Une app ouverte depuis le Finder ne reçoit pas les variables du terminal. Si `CLAUDE_CONFIG_DIR` manque, Token Meter la demande au shell de connexion une fois au démarrage, avec 3 secondes au plus pour répondre ; sans réponse, il garde les dossiers habituels et arrête ce shell. Un programme que le shell laisse tourner en fond ne fait pas perdre la réponse.

## Base

- Format 3 (le format 3 ajoute les tables `imports` et `machines` et la colonne `responses.import_id`). Chaque changement de format est une étape de la liste `migrations` de `Database.swift`, faite dans une transaction ; avant la première étape, une copie de la base est posée dans `Backups/` (`TokenMeter-before-format3.sqlite`). Une étape qui échoue laisse la base telle qu'elle était.
- Une base du premier format (avant le format 2) est mise de côté sous le même nom suivi de `.format1`, une nouvelle se remplit depuis les journaux, puis l'ancienne est importée comme une base de Compteur : les jours que Claude Code a effacés depuis reviennent. Une base d'un format plus récent n'est jamais touchée.

## Sauvegardes et réparation (P-015)

- Une fois par jour, après une lecture des journaux, la base est copiée dans `Backups/` à côté d'elle (`TokenMeter-AAAA-MM-JJ.sqlite`). La copie passe par la sauvegarde de SQLite, depuis une connexion en lecture seule : la lecture des journaux et l'affichage continuent pendant ce temps. Elle s'écrit d'abord sous un nom provisoire, est contrôlée (`quick_check`), puis prend son nom d'un seul coup : une copie coupée en plein milieu ne remplace jamais une bonne copie. Les 7 dernières sont gardées.
- Une copie n'est pas faite si la base a moins de 90 % des réponses de la dernière copie : une base vidée par erreur ne chasse pas les bonnes copies.
- Au lancement, et quand une lecture tombe sur une base abîmée, la base est contrôlée. Abîmée, elle est gardée à côté (`.damaged`) et remplacée par la plus récente copie saine, puis complétée depuis les journaux. Compte aussi comme abîmée, quand une copie saine existe : une base vide (0 octet) ou absente, même si son fichier `-wal` est encore là, ou dont le numéro de format a été effacé (0 alors que ses tables sont là, négatif, ou plus de 1000). La copie remise en place a ses index refaits (`REINDEX`) : le contrôle rapide de SQLite ne les compare pas aux tables. Si la lecture retombe sur une avarie juste après une réparation, la suivante attend le prochain changement d'un journal : jamais de boucle. Sans copie saine, elle est refaite depuis les journaux, et les jours que les agents ont déjà effacés manquent. Le remplacement passe par un fichier `.restoring`, et sans copie l'avis attend dans un fichier `.repair-notice` : coupé en plein milieu, le remplacement se termine au lancement suivant et l'avis n'est pas perdu.
- Une seule ouverture ou réparation à la fois : les pages qui demandent des totaux pendant ce temps attendent qu'elle soit finie, puis lisent la nouvelle base. Après une réparation, la copie remise en place est complétée tout de suite et les pages se mettent à jour.
- Une copie coupée par un arrêt brutal (`.partial`) est effacée à la copie suivante ou au lancement suivant, dès qu'elle a plus d'une minute.
- Un bandeau, au-dessus de chaque page, dit ce qui s'est passé et le jour de la copie, jusqu'à ce qu'on clique sur OK.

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

## Graphique de Modèles

Un segment par modèle : pas de regroupement par famille. Les huit couleurs de la palette de référence du skill dataviz vont aux huit modèles qui ont le plus coûté depuis le début (rang sur tout l'historique, pour qu'une période ne repeigne jamais un modèle) ; les suivants sont gris mais gardent leur nom. Des nuances d'une même couleur par famille ont été essayées et écartées : trois versions d'Opus ne se distinguaient pas assez, surtout pour un œil daltonien.

## Le widget et l'ouverture à la connexion (pas encore dans l'app)

- Le code est gardé : la cible `TokenMeterWidget`, `WidgetFeed`, `WidgetCard`, `LoginItem` et la vie en fond (`Background.swift`). `build.sh` fabrique la cible du widget pour qu'elle continue de compiler, mais ne la met pas dans l'app.
- `Features.widgetAndLogin` vaut `false` : pas de widget dans l'app, pas d'agent de connexion dans `Contents/Library/LaunchAgents`, pas d'onglet Général dans les Réglages, aucun fichier pour le widget, et fermer la fenêtre quitte l'app.
- L'app est signée sans certificat, donc sans équipe Apple et sans groupe d'apps : le widget ne peut pas encore recevoir ses chiffres comme dans la version d'origine. Le ticket du widget décide comment.
- Point d'entrée du widget : lié avec le `main` de Swift, il plante au chargement et la galerie l'ignore sans rien dire. Il faut `-e _NSExtensionMain` à l'édition des liens (`Package.swift`).

## Défauts connus, acceptés

- Une réponse importée de Compteur sans identifiant (clé `line:` faite du journal et de la position) compte deux fois si son journal est encore là, est réécrit, et que la ligne change de place : la réponse importée n'est jamais retirée, et la relecture lui donne une autre clé. Quelques réponses ont une telle clé dans la base qui a servi aux essais du ticket 04, et Claude Code ne réécrit presque jamais un journal.
- Quand une même session a des réponses sur ce Mac et sur le serveur, son projet est celui du journal de ce Mac, quel que soit l'ordre de la lecture et de l'import : les totaux par jour sont justes, mais les totaux par projet peuvent différer de ceux de Compteur pour ces réponses (10 dans la base des essais du ticket 04).
- Une base effacée exprès, à côté de sauvegardes saines, est reprise depuis la dernière : « Tout effacer » (ticket 07) devra traiter les sauvegardes aussi.
- Le nombre de sessions d'un projet peut en compter une de trop si une réponse est datée après aujourd'hui. Les coûts, tokens et réponses ne sont pas touchés.
- Mémoire et processeur sur 24 heures jamais mesurés.
- Sans autorisation d'enregistrement d'écran, les captures rendent la barre latérale et le segment choisi en blanc : c'est la capture de secours, pas l'app. Pour ces zones, regarder l'app elle-même.
- Avertissement AppKit « reentrant operation in its NSTableView delegate » pendant les captures, quand le détail d'un projet s'ouvre par programme.
