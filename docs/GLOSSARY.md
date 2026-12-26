# Token Meter : glossaire

Un seul nom par chose, partout : boutons, menus, titres, bulles, messages d'erreur. Interface en français pour l'instant, majuscule au premier mot seulement (« Prix inconnu », pas « Prix Inconnu »). L'anglais arrive avec sa propre colonne.

## Choses

| Term | Means | Not |
| --- | --- | --- |
| Agent | Un outil qui code avec un modèle d'IA et laisse des journaux sur le Mac (Claude Code, Codex…) | assistant, IA, outil |
| Réponse | Une réponse d'un modèle, comptée une seule fois même si le journal l'écrit sur plusieurs lignes | message, requête, ligne, appel |
| Journal | Un fichier où un agent enregistre une session, comme `~/.claude/projects` pour Claude Code | log, transcript, fichier JSONL |
| Session | Une conversation avec un agent, du début à la fin, sous-agents compris | conversation, chat, fil |
| Projet | Le dossier dans lequel l'agent a travaillé | dossier, repo, espace de travail |
| Modèle | Le modèle qui a produit la réponse (Opus 5.5, Fable 5.2…) | IA, moteur, version |
| Tokens | L'unité de consommation des modèles, entrée, sortie et cache réunis | jetons, crédits |
| Coût | Ce que les réponses auraient coûté au prix de l'API, en dollars | prix, dépense, facture, montant |
| Prix | Le tarif d'un modèle par million de tokens | coût, tarif |
| Prix inconnu | Un modèle absent de la table des prix ; ses réponses n'entrent pas dans le coût | 0 $, gratuit, non disponible |
| Précision | Ce qu'on peut croire des chiffres d'un agent : exacte, par session, incomplète, illisible | fiabilité, qualité, confiance |
| Ligne non reconnue | Une ligne de journal avec des tokens que Token Meter n'a pas su lire ; elle ne compte pas | erreur, ligne ignorée, ligne invalide |
| Réflexion | Les tokens qu'un modèle passe à réfléchir, déjà comptés dans la sortie | raisonnement, pensée, thinking |
| Carte de chaleur | La grille de l'année, une case par jour, plus foncée quand on a plus consommé | heatmap, calendrier, grille de contributions |
| Case | Un jour sur la carte de chaleur | cellule, carré, pixel |
| Mesure | Ce que compte la carte de chaleur : Dollars, Tokens ou Réponses | métrique, unité, mode |
| Série | Des jours d'affilée avec au moins une réponse | streak, suite, chaîne |
| Widget | La carte de chaleur et les chiffres récents posés sur le bureau du Mac (mot d'Apple). Pas encore dans l'app | gadget, vignette, mini-carte |
| En fond | Token Meter qui tourne sans fenêtre ni icône dans le Dock, pour tenir le widget à jour. Pas encore dans l'app | en arrière-plan, caché, en veille |
| Lecture des journaux | Le passage où Token Meter lit les journaux pour remplir sa base | import, indexation, synchronisation, scan |
| Activité | La page de la carte de chaleur et des habitudes | Heatmap, Historique, Calendrier |
| Vue d'ensemble | La page des totaux récents | Accueil, Tableau de bord, Résumé |
| Projets | La page qui classe les projets par coût | Dossiers, Espaces |
| Modèles | La page qui compare les modèles | IA, Moteurs |

## Actions

| Term | Means | Not |
| --- | --- | --- |
| Couper un agent | Ne plus lire un agent et le retirer des totaux, sans effacer son historique | désactiver, supprimer, masquer |
| Remettre un agent | Faire revenir un agent coupé dans la lecture et les totaux | réactiver, restaurer |
| Réessayer | Relancer la lecture des journaux après un échec ou un dossier vide | recharger, actualiser |
| Ouvrir Token Meter à la connexion | Démarrer Token Meter en fond à l'ouverture de la session (Réglages > Général). Pas encore dans l'app | lancer au démarrage, démarrage automatique |
| Afficher dans le Finder | Montrer le dossier d'un projet dans le Finder (mot d'Apple) | ouvrir le dossier, révéler |
| Copier le chemin | Mettre le chemin du projet dans le presse-papiers | copier l'adresse |
| Réglages | La fenêtre des préférences (mot d'Apple, Commande-virgule) | Préférences, Options, Paramètres |
| Quitter Token Meter | Fermer l'app complètement (mot d'Apple) | sortir, arrêter |

## Formats

| Quoi | Format | Exemple |
| --- | --- | --- |
| Dollars | deux décimales, virgule, espace insécable avant `$` | 12,40 $ · 1 234,56 $ |
| Tokens | arrondi avec k ou M au-delà de 10 000 | 8 450 tokens · 12,3 k tokens · 1,2 M tokens |
| Réponses | entier, pluriel accordé | 1 réponse · 84 réponses |
| Date dans une phrase | jour de la semaine, jour, mois, année | mardi 3 novembre 2026 |
| Mois sur la carte | abrégé | janv. févr. mars avr. mai juin juil. août sept. oct. nov. déc. |
| Jours sur la carte | abrégé, un sur deux | lun. mer. ven. |
