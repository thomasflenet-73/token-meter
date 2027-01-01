# Token Meter : glossaire

Un seul nom par chose, partout : boutons, menus, titres, bulles, messages d'erreur, dans chaque langue. Le français garde la majuscule au premier mot seulement (« Prix inconnu »). L'anglais suit l'usage d'Apple : majuscule à chaque mot dans les titres, les boutons et les menus (« Busiest Hours », « Show in Finder »), au premier mot seulement dans les phrases, les bulles et les étiquettes (« Unknown price », « Cost per hour, over the last 30 days »).

Les mots vivent dans le catalogue `Localization/Localizable.xcstrings` : la clé est la phrase anglaise, le français est sa traduction. Changer un mot partout se fait avec `tools/strings.py rename` (voir `docs/LANGUES.md`).

## Choses

| Français | English | Means | Not |
| --- | --- | --- | --- |
| Agent | Agent | Un outil qui code avec un modèle d'IA et laisse des journaux sur le Mac (Claude Code, Codex…) | assistant, IA, outil |
| Réponse | Response | Une réponse d'un modèle, comptée une seule fois même si le journal l'écrit sur plusieurs lignes | message, requête, ligne, appel / message, request, call |
| Journal | Log | Un fichier où un agent enregistre une session, comme `~/.claude/projects` pour Claude Code | transcript, fichier JSONL / journal, transcript |
| Session | Session | Une conversation avec un agent, du début à la fin, sous-agents compris | conversation, chat, fil / chat, thread |
| Projet | Project | Le dossier dans lequel l'agent a travaillé | dossier, repo, espace de travail / folder, workspace |
| Modèle | Model | Le modèle qui a produit la réponse (Opus 5.5, Fable 5.2…) | IA, moteur, version / engine, AI |
| Tokens | Tokens | L'unité de consommation des modèles, entrée, sortie et cache réunis | jetons, crédits / credits |
| Coût | Cost | Ce que les réponses auraient coûté au prix de l'API, en dollars | prix, dépense, facture, montant / spend, bill, price |
| Prix | Price | Le tarif d'un modèle par million de tokens | coût, tarif / cost, rate |
| Prix inconnu | Unknown price | Un modèle absent de la table des prix ; ses réponses n'entrent pas dans le coût | 0 $, gratuit, non disponible / free, n/a |
| Précision | Accuracy | Ce qu'on peut croire des chiffres d'un agent : exacte, par session, incomplète, illisible | fiabilité, qualité, confiance / reliability, quality |
| Ligne non reconnue | Unrecognized line | Une ligne de journal avec des tokens que Token Meter n'a pas su lire ; elle ne compte pas | erreur, ligne ignorée / error, skipped line |
| Forme des journaux | Format of its logs | La façon dont un agent écrit ses journaux ; quand elle change, le bandeau dit que ses chiffres sont sans doute trop bas | format de fichier, structure, schéma / file format, schema |
| Relevé de tokens | Token reading | Une ligne d'un journal qui donne des tokens (un relevé de Codex, une réponse de Claude Code) | compteur, mesure / counter, record |
| Réflexion | Reasoning | Les tokens qu'un modèle passe à réfléchir, déjà comptés dans la sortie | raisonnement, pensée / thinking |
| Carte de chaleur | Heatmap | La grille de l'année, un carré par jour, plus foncée quand on a plus consommé | calendrier, grille de contributions / calendar, contribution graph |
| Carré | Square | Un jour sur la carte de chaleur (« Un carré par jour ») | case, cellule, pixel / cell, tile |
| Mesure | Measure | Ce que compte la carte de chaleur : Dollars, Tokens ou Réponses | métrique, unité, mode / metric, unit |
| Série | Streak | Des jours d'affilée avec au moins une réponse | suite, chaîne / run, chain |
| Widget | Widget | Un des trois panneaux à poser sur le bureau du Mac : Carte de chaleur, Projets, Jour par jour (mot d'Apple) | gadget, vignette |
| En fond | In the background | Token Meter qui tourne sans fenêtre ni icône dans le Dock, pour tenir le widget à jour | en arrière-plan, caché / hidden, asleep |
| Lecture des journaux | Reading logs | Le passage où Token Meter lit les journaux pour remplir sa base | import, indexation, synchronisation / import, indexing, sync |
| Activité | Activity | La page de la carte de chaleur et des habitudes | Heatmap, Historique / History |
| Vue d'ensemble | Overview | La page des totaux récents | Accueil, Tableau de bord / Home, Dashboard |
| Où part l'argent | Where the Money Goes | Sur la Vue d'ensemble, les projets, les modèles et les agents qui ont coûté le plus sur les 30 derniers jours | répartition, classement / breakdown, top |
| Projets | Projects | La page qui classe les projets par coût | Dossiers / Folders |
| Modèles | Models | La page qui compare les modèles | IA, Moteurs / Engines |
| Fournisseur | Provider | L'entreprise qui fait un modèle (Anthropic, OpenAI, Google…) ; les modèles sont regroupés par fournisseur sur la page Modèles | éditeur, marque, famille / vendor, brand, family |
| Mes habitudes | My Habits | Les heures et les jours où l'on consomme le plus, sur la page Activité | statistiques / stats |
| Équivalent API | API equivalent | Ce que coûteraient les réponses au prix public de l'API, sans tenir compte d'un abonnement | facture / bill |
| Machine | Machine | L'ordinateur d'où viennent des réponses : ce Mac, ou le serveur dont Compteur avait gardé les réponses | ordinateur / computer, device |
| Base | Database | Le fichier où Token Meter garde ses chiffres, dans `~/Library/Application Support/Token Meter/` | base de données, stockage / store, storage |
| Sauvegarde | Backup | Une copie de la base faite chaque jour, les 7 dernières gardées | copie, archive / copy, snapshot |
| Serveur | Server | La machine des réponses que Compteur avait reçues du serveur | VPS, distant / remote |
| Mode discret | Discreet Mode | Les noms et chemins des projets remplacés par « Projet 1 », « Projet 2 »… sur chaque page, pour montrer l'écran (menu Présentation, ⇧⌘D). Le numéro suit l'ordre de première utilisation et ne change pas tant que le mode reste allumé | mode privé, masquer / private mode, hide, presenter mode |
| Projet 1 | Project 1 | Le nom d'un projet en mode discret | anonyme, projet caché / anonymous |
| Dossier choisi | Chosen Folder | Le dossier qu'on a donné à un agent dans Réglages > Agents ; il remplace les dossiers trouvés | dossier personnalisé / custom folder |
| Prix corrigé | Price set by hand | Un prix donné à la main dans Réglages > Prix ; il vaut pour tous les jours du modèle | prix personnalisé, surcharge / custom price, override |
| D'où vient ce chiffre ? | Where Does This Number Come From? | Le panneau qu'ouvre un clic sur un montant : ses réponses, ses prix, ce qui a été mis de côté | détail du coût, explication / breakdown, cost details |
| Ligne en double | Repeated log line | Une ligne de journal qui répète une réponse déjà comptée ; elle est mise de côté | copie, redondance / duplicate, copy |
| Coût annoncé | Announced cost | Le coût qu'un agent écrit lui-même dans ses journaux, montré à côté du nôtre | coût réel, vrai coût / actual cost |
| Prix appliqué | Price applied | Le prix d'un million de tokens qui a servi pour une réponse, celui de son jour | tarif / rate |
| Nouvelle version | New version | Une version de Token Meter plus récente que celle qui tourne ; un bandeau l'annonce | mise à niveau, release / upgrade, release |
| Bienvenue dans Token Meter | Welcome to Token Meter | La feuille du premier lancement : les sessions trouvées, ce qui est gardé, les agents illisibles. Aide > Bienvenue dans Token Meter la rouvre | visite, assistant, démarrage / tour, onboarding, setup |
| Sessions trouvées sur ce Mac | Sessions Found on This Mac | Les sessions dont un journal est sur le Mac, comptées avant toute lecture | conversations, fichiers / files |
| Installés, mais pas lisibles | Installed, but Not Readable | Les agents installés dont Token Meter ne peut pas montrer les tokens, chacun avec sa raison | non pris en charge, incompatibles / unsupported |
| Aucun agent trouvé sur ce Mac | No Agent Found on This Mac | L'écran d'un Mac sans aucun journal, à la place de chaque page | vide, rien à afficher / empty, no data |
| À propos de Token Meter | About Token Meter | La fenêtre de la version, de la licence et des crédits (mot d'Apple) | infos, version / info |
| Dernières erreurs | Last errors | Ce qui a échoué dans Token Meter, gardé pour le texte de « Signaler un problème » | journal, incidents / log, incidents |

## Actions

| Français | English | Means | Not |
| --- | --- | --- | --- |
| Couper un agent | Turn Off an agent | Ne plus lire un agent et le retirer des totaux, sans effacer son historique | désactiver, supprimer / disable, remove |
| Remettre un agent | Turn Back On an agent | Faire revenir un agent coupé dans la lecture et les totaux | réactiver, restaurer / enable, restore |
| Commencer | Get Started | Fermer l'accueil et montrer les chiffres | continuer, OK, suivant / continue, next |
| Afficher les licences | Show Licenses | Montrer le texte des licences dans À propos ; « Afficher les crédits » y revient | voir, mentions légales / view, legal |
| Réessayer | Try Again | Relancer la lecture des journaux après un échec, un dossier vide ou sur un Mac sans agent (mot d'Apple) | recharger, actualiser / reload, refresh |
| Ouvrir Token Meter à la connexion | Open Token Meter at Login | Démarrer Token Meter en fond à l'ouverture de la session (Réglages > Général) | lancer au démarrage / launch at startup |
| Afficher dans le Finder | Show in Finder | Montrer le dossier d'un projet dans le Finder (mot d'Apple) | ouvrir le dossier / reveal |
| Afficher le détail | Show Details | Ouvrir la page Agents sur l'agent dont parle le bandeau de forme des journaux | voir plus, en savoir plus / more, learn more |
| Afficher les agents | Show Agents | Ouvrir la page Agents quand le bandeau parle de plusieurs agents | voir tout / see all |
| Copier le chemin | Copy Path | Mettre le chemin du projet dans le presse-papiers | copier l'adresse / copy address |
| Réglages | Settings | La fenêtre des préférences (mot d'Apple, Commande-virgule) | Préférences, Options / Preferences |
| Changer de dossier… | Choose Folder… | Donner à un agent le dossier où lire ses journaux (Réglages > Agents) | parcourir, modifier le chemin / browse, edit path |
| Revenir aux dossiers d'origine | Use Original Folders | Rendre à un agent les dossiers trouvés sur le Mac | réinitialiser / reset |
| Corriger le prix… | Set Price… | Donner à la main le prix d'un modèle (Réglages > Prix) | modifier, surcharger / edit, override |
| Revenir au prix d'origine | Use Original Price | Retirer une correction : le prix de la table revient | réinitialiser, supprimer / reset, delete |
| Mettre à jour maintenant | Update Now | Télécharger la table des prix tout de suite (Réglages > Prix) | rafraîchir, actualiser / refresh |
| Sauvegarder maintenant | Back Up Now | Refaire tout de suite la sauvegarde du jour (Réglages > Données) | exporter, copier / export, copy |
| Restaurer… | Restore… | Remettre une sauvegarde à la place de la base, après avoir gardé une copie de la base du moment (« Avant une restauration », avec la date et l'heure) | revenir en arrière, importer / roll back, import |
| Importer l'historique de Compteur | Import Compteur History | Ajouter les jours que Compteur avait gardés et que les journaux n'ont plus (seulement si une base de Compteur existe) | migrer, fusionner / migrate, merge |
| Tout effacer… | Erase All Data… | Effacer la base, ses sauvegardes et les prix corrigés, puis relire les journaux restés sur le Mac. Jamais un journal d'agent | réinitialiser, supprimer / reset, delete all |
| Copier pour mon agent | Copy for My Agent | Mettre dans le presse-papiers une phrase qui demande à son agent de code d'installer la nouvelle version (dans le menu : Copier la demande de mise à jour pour mon agent) | demander à l'IA / ask AI |
| Copier la commande de mise à jour | Copy Update Command | Dans le menu seulement : mettre dans le presse-papiers la commande, à coller dans Terminal | installer, télécharger / install, download |
| Retirer Token Meter | Remove Token Meter | Mettre l'app à la corbeille et arrêter son ouverture à la connexion, avec `token-meter uninstall` dans Terminal. Les données restent, sauf si la personne répond oui | désinstaller, supprimer / delete |
| Ignorer cette version | Ignore This Version | Retirer le bandeau jusqu'à la version suivante ; Réglages > Général garde le bouton pour l'agent | plus tard, fermer / later, dismiss |
| Signaler un problème… | Report a Problem… | Montrer puis copier un texte sans nom de projet ni chiffre (menu Aide, ⇧⌘R), et ouvrir la page GitHub où le coller. Rien n'est envoyé | envoyer un rapport, assistance / send report, support |
| Quitter Token Meter | Quit Token Meter | Fermer l'app complètement (mot d'Apple) | sortir, arrêter / exit |

## Formats

Les nombres, les dates, les heures et le premier jour de la semaine suivent la région du Mac (Réglages Système > Général > Langue et région), les mots suivent sa langue. Les deux peuvent différer : un Mac en anglais avec une région française écrit « $1 234,50 » et « Tuesday 1 December 2026 ». Tout passe par `Formats` (`Sources/TokenMeterKit/Formats.swift`), qui utilise les formats d'Apple : rien n'est écrit à la main.

| Quoi | France (fr_FR) | États-Unis (en_US) |
| --- | --- | --- |
| Dollars | 12,40 $ · 1 234,56 $ | $12.40 · $1,234.56 |
| Tokens, jusqu'à 9 999 | 8 450 tokens | 8,450 tokens |
| Tokens, au-delà | 12,3 k tokens · 1,2 M tokens · 10 k tokens | 12.3K tokens · 1.2M tokens · 10K tokens |
| Réponses, pluriel de la langue | 0 réponse · 1 réponse · 84 réponses | 0 responses · 1 response · 84 responses |
| Pourcentage | 42 % · 4,2 % · < 0,1 % | 42% · 4.2% · < 0.1% |
| Date dans une phrase | mardi 1 décembre 2026 | Tuesday, December 1, 2026 |
| Date courte | 1 déc. 2026 | Dec 1, 2026 |
| Heure d'un moment | 09:05 | 9:05 AM |
| Heure seule (barres des heures) | 0 h · 14 h | 12 AM · 2 PM |
| Mois sur la carte | janv. févr. mars… déc. | Jan Feb Mar… Dec |
| Jours sur la carte | lun. mer. ven. | Mon Wed Fri |
| Premier jour de la semaine | lundi | dimanche |

Une région qui écrit l'heure seule par un nombre nu (Royaume-Uni, anglais avec une région française) reçoit les minutes : « 09:00 », pour qu'on lise une heure.
