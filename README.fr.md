# Token Meter

[Read in English](README.md)

Une app Mac qui montre combien de tokens vos agents de code consomment, ce que cela coûterait au prix de l'API, et où ça part : par jour, par projet, par modèle.

![La page Vue d'ensemble de Token Meter, avec des chiffres inventés](docs/images/overview-fr.png)

## Installer

Il faut un Mac à puce Apple et macOS 26 ou plus récent. Copiez cette phrase, et donnez-la à votre agent de code (Claude Code, Codex…) sur ce Mac :

```
Installe Token Meter sur mon Mac en suivant ce guide : https://github.com/thomasflenet-73/token-meter/blob/main/INSTALL.md
```

Il fait le travail. En route, il vous demandera sans doute d'autoriser des commandes, comme d'habitude. Il revient aussi vers vous pour ceci :

- **Votre accord pour installer.** Apple n'a pas vérifié cette app. Elle n'a pas de certificat Apple, qui se paie chaque année. L'installer, c'est faire confiance à la personne qui l'a écrite, et son code est ici, lisible par tous.
- **Votre historique.** Claude Code efface ses conversations après 30 jours, sauf celles commencées dans l'app de bureau Claude, et Token Meter ne peut pas compter ce qui a déjà disparu. Votre agent vous propose de les garder dix ans. En échange, elles prennent de plus en plus de place sur le disque, et y restent lisibles.
- **Un clic, si macOS bloque l'app.** Dans Réglages Système > Confidentialité et sécurité, descendez jusqu'au message qui parle de Token Meter, et cliquez sur **Ouvrir quand même**.
- **Homebrew, si votre Mac ne l'a pas.** C'est l'outil gratuit qui télécharge l'app. Votre agent vous dit où cliquer. Il faut le mot de passe d'un administrateur du Mac.

L'app n'a été installée jusqu'ici que sur le Mac de son auteur. Un Mac géré par une entreprise peut la refuser.

## Les agents qu'elle lit

| Agent | Précision | Vérifié |
| --- | --- | --- |
| Claude Code | Exact : chaque réponse a ses tokens et sa date | Sur de vrais journaux |
| Codex | Exact, ou Incomplet quand des sessions n'ont gardé aucun compte de tokens (celles de `codex exec`, par exemple) | Pas encore sur de vrais journaux, seulement sur des journaux d'essai, face à un autre outil (ccusage) |

Elle ne sait pas lire Cursor, Warp, Kiro, Devin, Windsurf ni Amp. Quand l'un d'eux est sur votre Mac, l'app dit pourquoi.

**Un montant n'est pas une facture.** C'est ce que vos tokens coûteraient au prix de l'API, même si vous payez un abonnement.

## Ce qu'elle lit, et ce qu'elle envoie

- Elle lit les journaux que ces agents gardent déjà sur votre Mac, sans jamais les modifier.
- De chaque réponse, elle garde les tokens, le modèle, la date, la session et le dossier du projet. Jamais ce que vous écrivez, ce que l'agent répond, ni vos identifiants de connexion.
- Son historique reste sur votre Mac, même quand un agent efface ses vieux journaux. Ouvrez l'app au moins une fois par mois, pour qu'elle les ait lus à temps.
- **Elle n'envoie rien sur vous ni sur votre consommation.** Une fois par jour, elle télécharge deux fichiers publics : la table des prix (chez models.dev, ou LiteLLM sur GitHub en secours) et le numéro de la dernière version (sur GitHub). Les deux se coupent dans les Réglages. Comme pour tout téléchargement, ces sites voient votre adresse IP.

## Bon à savoir

- Trois widgets se posent sur le bureau : Carte de chaleur, Projets et Jour par jour. Faites Contrôle-clic sur le bureau, choisissez Modifier les widgets, et cherchez Token Meter.
- Fermer la fenêtre ne quitte pas l'app : elle reste en fond pour tenir les widgets à jour. Commande-Q la quitte. Après un redémarrage du Mac, rouvrez-la, ou activez Ouvrir Token Meter à la connexion dans Réglages > Général.

## Mettre à jour, ou retirer

Quand une nouvelle version existe, l'app le dit, avec un bouton qui copie ce qu'il faut donner à votre agent.

Pour la retirer, dites à votre agent :

```
Retire Token Meter de mon Mac en suivant ce guide : https://github.com/thomasflenet-73/token-meter/blob/main/INSTALL.md
```

Il vous demande si vous voulez garder votre historique.

## Un problème ?

Dans l'app, Aide > Signaler un problème prépare un texte sans vos noms de projets ni vos chiffres. Copiez-le, puis collez-le dans un [nouveau message sur GitHub](https://github.com/thomasflenet-73/token-meter/issues/new), en ajoutant ce que vous étiez en train de faire. Il faut un compte GitHub, gratuit, et tout le monde peut lire ce message. Votre agent peut vous aider à l'envoyer.

L'app est partagée telle quelle, sans promesse d'assistance. [Licence MIT](LICENSE), [crédits](CREDITS.md).

## Sans agent

Avec [Homebrew](https://brew.sh/fr/), dans le Terminal :

```bash
brew install thomasflenet-73/apps/token-meter
```

```bash
token-meter
```

Pour mettre à jour :

```bash
brew update && brew upgrade thomasflenet-73/apps/token-meter && token-meter
```

Pour retirer :

```bash
token-meter uninstall && brew uninstall token-meter
```

Pour garder les conversations de Claude Code plus de 30 jours, ajoutez `"cleanupPeriodDays": 3650` dans `~/.claude/settings.json`. Le reste est dans le [guide](INSTALL.md) (en anglais).
