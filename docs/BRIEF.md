# Token Meter

Une app Mac qui montre combien de tokens consomment les agents de code installés sur la machine, ce que ça vaudrait au prix de l'API, et où ça part. Elle s'adresse à des gens qui codent avec un ou plusieurs agents, pas forcément Claude Code.

Identifiant de l'app : `org.tokenmeter.app`. Commande prévue : `token-meter`.

## Pour qui
Des gens qui codent avec un ou plusieurs agents (Claude Code, Codex, Copilot, Gemini…), sur un Mac à puce Apple sous macOS 26 ou plus, et qui savent coller une commande dans le Terminal.

## Ce qu'on vient y faire
1. Voir son année en carte de chaleur, tous agents réunis.
2. Savoir ce qu'on a consommé sur 24 heures, 7 jours et 30 jours.
3. Voir quel projet, quel agent et quel modèle consomment le plus.
4. Vérifier d'où vient un chiffre quand il surprend.

## La promesse
Dans cet ordre quand il faut trancher :
1. Des chiffres justes, et une étiquette claire quand ils ne le sont qu'à peu près.
2. Rien ne sort du Mac.
3. L'historique reste, même quand un agent efface ses journaux.
4. Une vraie app Mac, calme et rapide.

## Forme
Une fenêtre avec barre latérale et une fenêtre de réglages. Un widget de bureau. En français et en anglais, selon la langue du Mac. Pas de compte, pas de service en ligne.

Pages de la fenêtre : Vue d'ensemble, Activité (carte de chaleur et habitudes), Projets, Agents, Modèles.

## Données
- Réponse : identifiant (pour ne pas compter deux fois), date et heure, modèle, projet (dossier de travail), session, tokens en entrée, en sortie, écrits en cache (5 min et 1 h), lus en cache, recherches web, vitesse.
- Projet : chemin du dossier, nom affiché, première et dernière utilisation.
- Prix : modèle, prix par million de tokens en entrée, en sortie, en écriture de cache 5 min et 1 h, en lecture de cache.

Sources aujourd'hui : les journaux de Claude Code (`~/.claude/projects`, sous-agents compris) et ceux de Codex (`~/.codex`), lus sans jamais être modifiés. Token Meter garde sa propre copie de l'historique pour ne rien perdre quand un agent fait le ménage, et ne relit que ce qui a changé. Les autres agents arrivent un par un.

## Installation
Par Homebrew, sans compte Apple Developer : l'app est signée sur la machine qui la fabrique, sans certificat. `brew install` télécharge un paquet déjà fabriqué, puis la commande `token-meter` met l'app dans le dossier Applications de la personne et l'ouvre. Installée ainsi, elle s'est ouverte sans alerte de macOS dans nos essais ; aucun autre Mac n'a encore été essayé. `token-meter uninstall` la retire, et demande avant de toucher aux données.

## Pas dans la première version
- Les limites du forfait (fenêtre de 5 heures, semaine).
- L'export des données.
- Plusieurs machines réunies (prévu plus tard).
- iPhone, équipes.
