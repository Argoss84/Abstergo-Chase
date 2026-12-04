# Serveur Discord BVP : plan de réalisation

> **Pour les agents :** sous-compétence requise : superpowers:executing-plans (choisi : exécution dans la session). Les étapes utilisent des cases `- [ ]`.

**But :** construire le serveur Discord communautaire de Broken Veil Protocol à partir d'une description versionnée, appliquée par un script lancé depuis GitHub Actions.

**Architecture :** `Discord/serveur.json` décrit l'état voulu du serveur. Un paquet Python sans dépendance (`Discord/bvp_discord/`) fait trois choses : il valide la description, il calcule les écarts avec l'état réel du serveur (fonction pure, testée), puis il les applique par l'API REST v10 de Discord. Un workflow `workflow_dispatch` l'exécute, avec la clé du bot en secret. Les étapes que Discord réserve à une personne se font dans le Chrome de l'utilisateur.

**Pile :** Python ≥ 3.10, bibliothèque standard seulement (`urllib`, `json`, `unittest`), GitHub Actions, Claude in Chrome.

**Spec :** `docs/superpowers/specs/2026-12-02-serveur-discord-design.md`

## Contraintes globales

- Français, vouvoiement ; glossaire de la revue de marque : Agent/Agents, Rogue/Rogues (majuscule), objectif, pirater, capturer (Agent → Rogue uniquement), partie, terrain, salon de jeu.
- **Aucun rôle Agent ni Rogue** sur Discord.
- Zones (rôles et étiquettes de cherche-partie, dans cet ordre) : Aix-en-Provence, Auvergne-Rhône-Alpes, Bourgogne-Franche-Comté, Bretagne, Centre-Val de Loire, Corse, Grand Est, Hauts-de-France, Île-de-France, Normandie, Nouvelle-Aquitaine, Occitanie, Pays de la Loire, Provence-Alpes-Côte d'Azur, Outre-mer (15 zones ≤ 20 étiquettes). L'étiquette Aix-en-Provence vient en premier.
- Le script ne supprime jamais rien. Il retrouve chaque élément par son nom, le crée s'il manque et le met à jour s'il diffère.
- La clé est lue uniquement depuis `DISCORD_BOT_TOKEN`, et l'identifiant du serveur depuis `DISCORD_GUILD_ID`. Aucune clé dans le dépôt.
- Droits du bot à l'invitation : View Channel, Send Messages, Read Message History, Manage Messages, Manage Threads, Manage Channels, Manage Roles, Manage Guild, Moderate Members, soit l'entier `1116960009264`. Jamais Administrator. Un bot ne peut accorder que des droits qu'il possède : aucun rôle ni aucune permission de salon du fichier ne doit dépasser cette liste.
- Accueil : au moins 7 salons par défaut, dont au moins 5 où @everyone peut écrire.
- Limites : sujet d'un salon ≤ 1024 caractères, consignes d'un forum ≤ 4096, message ≤ 2000.

## Points d'attention de la relecture

1. **Relancer le script sur un serveur déjà construit** doit annoncer « 0 changement » et ne rien recréer. Cas testé dans la tâche 2.
2. **Clé ou identifiant de serveur absent ou faux** : le script s'arrête avec un message clair en français, sans afficher la clé (tâches 3 et 4).
3. **Limitation de débit de Discord (429)** : le script attend `retry_after`, puis réessaie (tâche 3).
4. **Description invalide** (étiquette en trop, rôle inconnu dans une permission, droit hors de la liste du bot, rôle Agent ou Rogue) : erreur avant tout appel réseau (tâche 1).
5. **Mode Communauté pas encore actif** au moment de créer #annonces (type annonce) et de configurer l'accueil : l'ordre des étapes garantit que la Communauté est activée avant (tâche 3).

---

### Tâche 1 : description du serveur et validation

**Fichiers :**
- Créer : `Discord/serveur.json`, `Discord/textes/regles.md`, `Discord/textes/cherche-partie.md`, `Discord/textes/bugs.md`, `Discord/textes/idees.md`, `Discord/bvp_discord/__init__.py`, `Discord/bvp_discord/config.py`, `Discord/README.md`
- Test : `Discord/tests/test_config.py`

**Interfaces :**
- Produit : `load_config(path: str) -> dict` (JSON chargé, avec les textes inclus à la place des chemins `"texte": "textes/x.md"`) ; `validate(cfg: dict) -> list[str]` (liste d'erreurs en français, vide si tout est valide) ; `PERMISSIONS: dict[str, int]` (nom en MAJUSCULES vers bit) ; `BOT_PERMISSIONS: set[str]`.
- Format de `serveur.json` :
  - `roles` : `[{name, color, mentionable, hoist, permissions:[...]}]`
  - `categories` : `[{name, overwrites:{role: {allow:[], deny:[]}}, channels:[{name, type: text|voice|forum|announcement, topic?, texte?, tags?:[{name, emoji?}], default_reaction?, overwrites?, community?: "rules"|"updates", automod_log?: true}]}]`
  - `onboarding` : `{default_channels:[noms], prompts:[{title, options:[{title, roles:[noms]}]}]}`
  - `automod` : `[{name, kind: invites|mention_spam|spam|keywords, keywords?:[...], alert_channel}]`
  - `icon` : chemin relatif à `Discord/`
  - Les noms de rôles spéciaux sont `"@everyone"`.

- [ ] **Étape 1 : écrire les tests qui échouent**, dans `test_config.py` (`unittest`) :
  - `test_fichier_reel_valide` : `validate(load_config("Discord/serveur.json")) == []`.
  - `test_quinze_zones_dans_l_ordre` : noms des étiquettes de `cherche-partie` == la liste des contraintes globales.
  - `test_aucun_role_de_camp` : aucun rôle dont le nom vaut Agent, Agents, Rogue ou Rogues.
  - `test_trop_d_etiquettes` : 21 étiquettes, l'erreur mentionne « 20 ».
  - `test_role_inconnu_dans_overwrite` : l'erreur nomme le rôle.
  - `test_droit_hors_bot` : `ADMINISTRATOR` sur un rôle, l'erreur nomme le droit.
  - `test_onboarding_minimum` : 6 salons par défaut, une erreur.
  - `test_textes_trop_longs` : un sujet de 1025 caractères, une erreur.
  - `test_noms_uniques` : deux salons homonymes, une erreur.
- [ ] **Étape 2 :** `cd Discord && python3 -m unittest tests.test_config -v` échoue (module absent).
- [ ] **Étape 3 :** écrire `config.py`, `serveur.json` (structure exacte de la spec, section 5.1 ; rôles Équipe, Modérateur, Testeur et les 15 zones ; Modérateur reçoit MANAGE_MESSAGES, MANAGE_THREADS, MODERATE_MEMBERS) et les textes (règles, consignes des trois forums avec leur modèle de publication). Écrire aussi `README.md` : rôle du dossier, lancement local, workflow, et le rappel que la clé ne va jamais dans le dépôt.
- [ ] **Étape 4 :** la même commande passe (OK).
- [ ] **Étape 5 :** commit `feat(discord): description du serveur communautaire et validation`.

### Tâche 2 : calcul des écarts (fonction pure)

**Fichiers :**
- Créer : `Discord/bvp_discord/plan.py`
- Test : `Discord/tests/test_plan.py`

**Interfaces :**
- Consomme : `load_config`, `PERMISSIONS`.
- Produit :
  - `Action = dataclass(kind: str, target: str, payload: dict)`, où `kind` vaut `create_role`, `update_role`, `create_channel`, `update_channel`, `community`, `onboarding`, `automod_create`, `automod_update`, `message` ou `icon`.
  - `build_plan(cfg: dict, state: dict) -> list[Action]`. `state` vaut `{roles:[api], channels:[api], automod:[api], guild:{...}, onboarding:{...}, bot_messages:{channel_name: [api]}}`.
  - `overwrite_bits(names: list[str]) -> str`.
- Dans `payload`, les identifiants pas encore connus sont des références `"@role:Nom"` ou `"@channel:nom"`, que l'application résout (tâche 3).
- Ordre imposé :
  1. rôles ;
  2. catégories ;
  3. salons sans exigence de Communauté (#règles, #modération) ;
  4. `community` ;
  5. tous les autres salons (#annonces en type 5, forums en type 15) ;
  6. automod ;
  7. onboarding ;
  8. messages ;
  9. icône.
- Correspondance : un rôle correspond par son nom ; un salon par son nom et sa catégorie parente.

- [ ] **Étape 1 : écrire les tests qui échouent**
  - `test_serveur_vide` : avec l'état d'un serveur vide (seul @everyone), le plan crée 18 rôles et toutes les catégories et tous les salons, et l'index de `community` est supérieur à celui de `#règles` et inférieur à celui de `#annonces`.
  - `test_idempotent` : l'état reconstruit à partir des payloads du plan donne `build_plan == []`. C'est le point d'attention 1.
  - `test_mise_a_jour_sujet` : un salon existant au sujet différent produit exactement un `update_channel`.
  - `test_overwrites` : `#testeurs` refuse VIEW_CHANNEL à @everyone et l'accorde à Testeur, en bits.
  - `test_message_regles_inchange` : si le bot a déjà posté le texte exact, aucune action `message`.
  - `test_ne_supprime_rien` : un salon « général » hors description ne génère aucune action.
- [ ] **Étape 2 :** `python3 -m unittest tests.test_plan -v` échoue.
- [ ] **Étape 3 :** écrire `plan.py`.
- [ ] **Étape 4 :** les tests passent.
- [ ] **Étape 5 :** commit `feat(discord): calcul des écarts avec l'état du serveur`.

### Tâche 3 : client API, application et ligne de commande

**Fichiers :**
- Créer : `Discord/bvp_discord/api.py`, `Discord/bvp_discord/apply.py`, `Discord/setup.py`
- Test : `Discord/tests/test_apply.py`

**Interfaces :**
- Consomme : `build_plan`, `Action`, `load_config`, `validate`.
- Produit :
  - `class DiscordAPI(token: str, opener=urllib.request.urlopen)` avec `request(method, path, body=None) -> dict | list | None`. L'en-tête est `Authorization: Bot …` et l'agent `BVP-setup (https://github.com/Argoss84/Abstergo-Chase, 1)`. Sur un 429, la méthode attend `retry_after`, puis réessaie (5 fois au plus). Sur une autre erreur, elle lève `DiscordError(status, message)`.
  - `fetch_state(api, guild_id) -> dict`.
  - `apply_plan(api, guild_id, actions) -> int`. La fonction résout les références `@role:` et `@channel:` au fil des créations et renvoie le nombre d'actions faites.
  - `main(argv) -> int` dans `setup.py`, avec les options `--dry-run` et `--config` (par défaut `Discord/serveur.json`).
- Appels utilisés :
  - `GET/POST/PATCH /guilds/{id}/roles` ;
  - `GET/POST /guilds/{id}/channels`, `PATCH /channels/{id}` ;
  - `PATCH /guilds/{id}` pour la Communauté : `features` + `COMMUNITY`, `verification_level` 1, `explicit_content_filter` 2, `rules_channel_id`, `public_updates_channel_id`, `preferred_locale` `fr` ;
  - `GET/POST/PATCH /guilds/{id}/auto-moderation/rules` :
    - invitations : mot-clé type 1 avec `regex_patterns` `discord(\.gg|(app)?\.com/invite)/` ;
    - mentions : type 5, `mention_total_limit` 5 ;
    - spam : type 3 ;
    - actions : bloquer, et alerter dans #journal ;
  - `PUT /guilds/{id}/onboarding` (`mode` 0, `enabled` true, une question en liste déroulante, `required` true) ;
  - `GET /channels/{id}/messages?limit=50`, `POST` et `PATCH` pour les messages du bot ;
  - `PATCH /guilds/{id}` avec `icon` en data URI pour l'icône.

- [ ] **Étape 1 : écrire les tests qui échouent**, avec une fausse API en mémoire qui enregistre les appels :
  - `test_429_reessaie` : un opener factice renvoie 429 (`retry_after` 0), puis 200 ; la requête réussit et `sleep` est appelé une fois.
  - `test_erreur_sans_cle` : le message de `DiscordError` sur un 401 ne contient pas la clé.
  - `test_resolution_references` : `create_role` Testeur puis `create_channel` #testeurs ; l'overwrite envoyé porte l'identifiant renvoyé pour Testeur.
  - `test_dry_run_aucun_appel_ecriture` : `main(["--dry-run"])` sur la fausse API ne fait que des GET et affiche « N changements prévus ».
  - `test_variables_manquantes` : sans `DISCORD_BOT_TOKEN`, `main` renvoie 2 et affiche « DISCORD_BOT_TOKEN manquant ».
  - `test_description_invalide_avant_reseau` : avec une description invalide, `main` renvoie 1 sans aucun appel.
- [ ] **Étape 2 :** `python3 -m unittest tests.test_apply -v` échoue.
- [ ] **Étape 3 :** écrire `api.py`, `apply.py` et `setup.py`.
- [ ] **Étape 4 :** `python3 -m unittest discover -s tests -v` passe en entier.
- [ ] **Étape 5 :** commit `feat(discord): application du plan via l'API Discord`.

### Tâche 4 : workflow GitHub Actions

**Fichiers :**
- Créer : `.github/workflows/discord-setup.yml`

**Interfaces :**
- Consomme : `Discord/setup.py`.

- [ ] **Étape 1 :** écrire le workflow :
  - déclencheur `workflow_dispatch`, avec l'entrée `mode` (choix `simulation` ou `appliquer`, par défaut `simulation`) ;
  - `ubuntu-latest`, `actions/setup-python@v5` avec Python 3.12 ;
  - lancer les tests, puis `python Discord/setup.py`, avec `--dry-run` si `mode` vaut `simulation` ;
  - `env` : `DISCORD_BOT_TOKEN: ${{ secrets.DISCORD_BOT_TOKEN }}`, `DISCORD_GUILD_ID: ${{ vars.DISCORD_GUILD_ID }}` ;
  - `permissions: contents: read`.
- [ ] **Étape 2 :** vérifier la syntaxe avec `python3 -c "import yaml,sys; yaml.safe_load(open('.github/workflows/discord-setup.yml'))"` (si `yaml` est absent, relecture manuelle) : aucune erreur.
- [ ] **Étape 3 :** commit `ci(discord): workflow de construction du serveur`, puis pousser la branche `discord-serveur` après accord de l'utilisateur, et la fusionner dans la branche par défaut, pour que `workflow_dispatch` apparaisse.

### Tâche 5 : étapes à la main dans Chrome, puis mise en service

**Pas de fichier.** Vérification visuelle dans Discord.

- [ ] **Étape 1 :** créer le serveur « Broken Veil Protocol » sur discord.com, avec le compte de l'utilisateur, en partant de zéro. Supprimer les salons « général » créés d'office. Noter l'identifiant du serveur (dans l'URL).
- [ ] **Étape 2 :** dans le portail développeur, créer l'application « BVP », avec un bot public désactivé. L'**utilisateur** révèle la clé et la colle lui-même dans GitHub, dans Settings › Secrets › `DISCORD_BOT_TOKEN`. Claude crée la variable `DISCORD_GUILD_ID`.
- [ ] **Étape 3 :** inviter le bot avec `https://discord.com/oauth2/authorize?client_id=<id>&scope=bot&permissions=1116960009264&guild_id=<serveur>`.
- [ ] **Étape 4 :** lancer le workflow en `simulation`. Résultat attendu : la liste des changements prévus, sans erreur.
- [ ] **Étape 5 :** lancer le workflow en `appliquer`, puis le relancer en `simulation`. Résultat attendu : « 0 changement prévu ».
- [ ] **Étape 6 :** à la main, dans les paramètres du serveur, activer l'acceptation des règles (Sécurité › Vérification des membres), si l'API ne l'a pas fait. Retirer ensuite au rôle du bot Gérer le serveur et Gérer les rôles.
- [ ] **Étape 7 :** contrôler dans Discord :
  - les catégories et les salons ;
  - #testeurs et 🔒 ÉQUIPE invisibles pour un membre ordinaire (aperçu « Voir le serveur en tant que rôle ») ;
  - les étiquettes du forum, avec Aix-en-Provence en premier ;
  - l'accueil avec une seule question ;
  - le message des règles.
