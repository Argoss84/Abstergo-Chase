# Discord

Construit et maintient le serveur Discord communautaire de Broken Veil Protocol.

- `serveur.json` : description complète du serveur (rôles, catégories, salons, permissions, étiquettes des forums, accueil, AutoMod).
- `textes/` : règles et consignes des forums, en Markdown.
- `bvp_discord/` : validation de la description, calcul des écarts avec le serveur réel, appels à l'API Discord.
- `setup.py` : point d'entrée.

Le script retrouve chaque élément par son nom : il crée ce qui manque, met à jour ce qui diffère et **ne supprime jamais rien**. On peut le relancer sans risque.

## Lancer

**Depuis GitHub (recommandé) :** Actions › « Serveur Discord » › Run workflow.
- Choisir `simulation` pour voir les changements prévus, sans rien toucher.
- Choisir `appliquer` pour faire les changements.

Le workflow lit deux réglages du dépôt :
- le secret `DISCORD_BOT_TOKEN` (la clé du bot) ;
- la variable `DISCORD_GUILD_ID` (l'identifiant du serveur).

**En local**, sur un poste avec Python 3.10 ou plus et un accès à discord.com :

```bash
cd Discord
python -m unittest discover -s tests
DISCORD_BOT_TOKEN=... DISCORD_GUILD_ID=... python setup.py --dry-run
```

## Sécurité

- La clé du bot ne doit **jamais** être écrite dans un fichier du dépôt ni collée dans une conversation.
- Le bot n'a jamais le droit Administrateur.
- Une fois le serveur construit, retirez au rôle du bot les droits « Gérer le serveur » et « Gérer les rôles ». Rendez-les-lui avant de relancer le workflow en mode `appliquer`.

Le mode Communauté doit être activé manuellement dans Discord avant le script.
Sinon, celui-ci s’arrête avant les lectures AutoMod/accueil avec le code de sortie 4.
Une simulation a besoin de « Gérer le serveur » pour lire AutoMod ; « Gérer les rôles »
n’est nécessaire que pour appliquer des changements de rôles. Retirez les droits temporaires ensuite.

Chaque action est annoncée avant son application et l’action en échec est identifiée.
Pour examiner un écart d’accueil, utilisez `python setup.py --dry-run --onboarding-diagnostics`.
Le diagnostic affiche uniquement la configuration d’accueil, jamais la clé du bot.
Le test de non-régression utilise une réponse réelle du 2 décembre 2026 ; les associations
de salons et rôles sont comparées sans ordre, les questions et options gardent leur ordre visible.

## Communauté et annonces de versions

Invitation publique permanente vers **#règles**, utilisations illimitées :
[Rejoindre la communauté](https://discord.gg/BMBFQC3Haj).
Le forum [bugs](https://discord.com/channels/1577690629528363101/1577698452853362758)
accueille les signalements après l’adhésion au serveur.

Le workflow « Annoncer une version sur Discord » prépare l’étape ultérieure :
publication d’une release stable GitHub dans **#annonces**, puis diffusion aux salons abonnés.
Il est **désactivé par défaut**. Après vérification de la fiche publique Google Play,
définissez la variable de dépôt `DISCORD_RELEASE_ANNOUNCEMENTS=true`.
Il réutilise `DISCORD_BOT_TOKEN` et `DISCORD_GUILD_ID`, sans droit Administrateur.
Le message reprend le numéro de version, au plus trois puces des notes GitHub et le lien Play.
Les brouillons et préversions sont ignorés ; les mentions sont désactivées.
Les relances recherchent l’annonce dans les 100 derniers messages du bot et utilisent
un nonce pour éviter les doublons récents. Elles reprennent une diffusion interrompue.

L’application prépare les liens des paramètres et de fin de partie pour **1.0.17 (18)**,
après 1.0.16. La désignation de l’équipe, des testeurs, de la bêta à diffuser et des
date/heure/lieu du lancement à Aix reste en attente des choix du propriétaire.

## Modifier le serveur

1. Modifiez `serveur.json` ou un texte.
2. Lancez les tests.
3. Lancez le workflow en `simulation`, puis en `appliquer`.

Il n'y a pas de rôle Agent ni Rogue : le camp se décide dans l'application, d'une partie à l'autre.
