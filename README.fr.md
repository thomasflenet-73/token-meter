# Token Meter

[Read in English](README.md)

Une app Mac qui montre combien de tokens vos agents de code consomment, ce que cela coûterait au prix de l'API, et où ça part : par jour, par projet, par modèle.

![La page Vue d'ensemble de Token Meter, avec des chiffres inventés](docs/images/overview-fr.png)

## Installer

Vous pouvez demander à votre agent de code de le faire : « Installe Token Meter en suivant https://github.com/thomasflenet-73/token-meter/blob/main/README.fr.md ». Ou le faire vous-même.

Il faut un Mac à puce Apple, macOS 26 ou plus récent, et [Homebrew](https://brew.sh/fr/). Dans le Terminal, tapez ces deux commandes, l'une après l'autre :

```bash
brew install thomasflenet-73/apps/token-meter
```

```bash
token-meter
```

La première télécharge l'app. La seconde la met dans le dossier Applications de votre compte et l'ouvre.

**Apple n'a pas vérifié cette app.** Elle n'a pas de certificat Apple, qui se paie chaque année. L'installer, c'est faire confiance à la personne qui vous en a parlé, et le code est ici, lisible par tous.

**Si macOS la bloque**, ouvrez Réglages Système > Confidentialité et sécurité, descendez jusqu'au message qui parle de Token Meter, et cliquez sur **Ouvrir quand même**. L'app n'a été installée jusqu'ici que sur le Mac de son auteur : vous serez peut-être la première personne à voir ce message. Un Mac géré par une entreprise peut la refuser pour de bon.

## Garder votre historique

**Claude Code efface ses conversations après 30 jours**, sans prévenir, et Token Meter ne peut pas compter ce qui a déjà disparu. Une fois installée, l'app garde sa propre copie des chiffres, à condition de l'ouvrir au moins une fois par mois. Pour être tranquille, dites à Claude Code de garder ses conversations plus longtemps, en ajoutant cette ligne dans `~/.claude/settings.json` :

```json
"cleanupPeriodDays": 3650
```

Cela fait dix ans. En échange, vos conversations prennent de plus en plus de place sur le disque, et y restent lisibles. Ce qui a été effacé avant ne revient pas.

Les conversations commencées dans l'onglet Code de l'app de bureau Claude ne sont pas effacées au bout de 30 jours. Codex n'efface pas les siennes.

### Si vous êtes un agent qui installe l'app pour quelqu'un

1. Avant d'installer, dites à la personne qu'Apple n'a pas vérifié cette app.
2. Lisez `cleanupPeriodDays` dans ses réglages de Claude Code (`~/.claude/settings.json`, ou le dossier de `CLAUDE_CONFIG_DIR`). S'il manque ou s'il est court, expliquez ce qui précède, la place que cela prend sur le disque, et proposez de le mettre à 3650.
3. Ne le changez qu'après son accord. Changez cette ligne seulement, gardez tous les autres réglages, et ne baissez jamais une valeur que la personne a choisie.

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
- Son historique reste sur votre Mac, même quand un agent efface ses vieux journaux.
- **Elle n'envoie rien sur vous ni sur votre consommation.** Une fois par jour, elle télécharge deux fichiers publics : la table des prix (chez models.dev, ou LiteLLM sur GitHub en secours) et le numéro de la dernière version (sur GitHub). Les deux se coupent dans les Réglages. Comme pour tout téléchargement, ces sites voient votre adresse IP.

## Bon à savoir

- Trois widgets se posent sur le bureau : Carte de chaleur, Projets et Jour par jour. Faites Contrôle-clic sur le bureau, choisissez Modifier les widgets, et cherchez Token Meter.
- Fermer la fenêtre ne quitte pas l'app : elle reste en fond pour tenir les widgets à jour. Commande-Q la quitte. Après un redémarrage du Mac, rouvrez-la, ou activez Ouvrir Token Meter à la connexion dans Réglages > Général.

## Mettre à jour

L'app prévient quand une nouvelle version existe. Tapez alors :

```bash
brew update && brew upgrade thomasflenet-73/apps/token-meter && token-meter
```

## Retirer

Dans cet ordre, parce que la seconde commande retire la première :

```bash
token-meter uninstall
```

```bash
brew uninstall token-meter
```

La première met l'app à la corbeille, et demande avant d'effacer votre historique. Si vous avez utilisé un widget, macOS garde aussi un petit dossier protégé. Pour le jeter : dans le Finder, choisissez Aller > Aller au dossier, tapez `~/Library/Containers`, et cherchez `org.tokenmeter.app.widget` (le Finder peut l'afficher sous le nom Token Meter). Il ne gêne pas si vous le laissez.

## Un problème ?

Dans l'app, Aide > Signaler un problème prépare un texte sans vos noms de projets ni vos chiffres. Copiez-le et envoyez-le à la personne qui vous a parlé de Token Meter.

L'app est partagée telle quelle, sans promesse d'assistance. [Licence MIT](LICENSE), [crédits](CREDITS.md).
