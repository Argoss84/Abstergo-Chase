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

## Modifier le serveur

1. Modifiez `serveur.json` ou un texte.
2. Lancez les tests.
3. Lancez le workflow en `simulation`, puis en `appliquer`.

Il n'y a pas de rôle Agent ni Rogue : le camp se décide dans l'application, d'une partie à l'autre.
