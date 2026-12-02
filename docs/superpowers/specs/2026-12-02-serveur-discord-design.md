# Serveur Discord communautaire de Broken Veil Protocol : conception

**Date :** 2 décembre 2026
**Statut :** à valider

## 1. Intention

Broken Veil Protocol (BVP) est un jeu mobile de traque GPS entre amis (Android, Flutter) : des Agents traquent des Rogues qui piratent des objectifs dans le quartier. Le lancement aura lieu à **Aix-en-Provence**, mais l'application fonctionne **partout en France**.

Le serveur Discord doit jouer trois rôles à la fois :

1. **Trouver des joueurs près de chez soi** pour monter une partie, puisqu'une partie se joue dehors, à plusieurs.
2. **Recueillir les bugs, les idées et les retours des testeurs.**
3. **Accompagner le lancement** : annonces, actualités, événements à Aix.

## 2. Objectifs, non-objectifs et anti-objectifs

**Objectifs**
- Un serveur prêt à ouvrir le jour du lancement à Aix, et lisible avec 20 comme avec 2 000 membres.
- Une structure décrite dans un fichier et reconstruite par un script qu'on peut relancer : relancer le script met le serveur en conformité sans créer de doublons.
- Des textes (règles, accueil, descriptions de salons) dans le ton de la marque.

**Non-objectifs (pour plus tard)**
- Publier automatiquement les nouvelles versions de l'application dans #annonces. Le bot et le workflow pourront servir à le faire.
- Ajouter le lien d'invitation sur le site vitrine et dans l'application.
- Créer les événements de lancement à Aix (ils se créent à la main quand les dates sont connues).
- Un bot de jeu (statistiques, classement).

**Anti-objectifs (échec même si tout « marche »)**
- Un serveur qui paraît vide : des dizaines de salons par ville sans personne dedans.
- Un vocabulaire différent de celui de l'application et du site.
- Un bot avec des droits d'administrateur complets, ou une clé de bot qui se retrouve dans le dépôt ou dans une conversation.

## 3. Contraintes

- **Discord ne permet plus à un bot de créer un serveur.** Le serveur vide et l'application bot sont créés par une personne, dans le Chrome de l'utilisateur (Claude in Chrome).
- **Ni l'environnement cloud de Claude ni la machine virtuelle de l'ordinateur de l'utilisateur ne peuvent joindre discord.com** (vérifié : aucune réponse). Le script doit donc tourner ailleurs (voir 5.4).
- **Mode Communauté :** il exige un niveau de vérification au moins « faible », le filtre de contenu explicite pour tous les membres, un salon de règles et un salon de mises à jour réservé à la modération.
- **Accueil intégré (Onboarding) :** il exige au moins 7 salons par défaut, dont au moins 5 où @everyone peut écrire.
- **Forums :** 20 étiquettes au maximum par forum.
- **Langue :** français uniquement, au vouvoiement.
- **Glossaire :** celui de la revue de marque du 1er décembre (`revue-de-marque-broken-veil-protocol.md`, section 6), c'est-à-dire Agent/Agents et Rogue/Rogues avec majuscule, objectif, pirater, capturer (uniquement Agent → Rogue), salon, partie, terrain. Attention : dans Discord, « salon » désigne aussi un canal. Dans les textes, on parle de « salon de jeu » pour le salon de l'application, si l'ambiguïté se présente.

## 4. Approches envisagées

| Approche | Ce qu'elle implique | Compromis | Décision |
|---|---|---|---|
| A. Tout à la main dans Chrome | Claude clique tout dans l'interface Discord | Aucune clé à gérer, mais 30 à 60 min de clics, des erreurs de permissions faciles à manquer, rien à rejouer | Écartée |
| **B. Hybride** | Création du serveur et du bot dans Chrome, puis un script construit tout le reste depuis un fichier de description | Il faut gérer une clé de bot, mais tout est reproductible, versionné et modifiable ; le bot sert ensuite aux annonces | **Retenue par l'utilisateur** |
| C. Modèle Discord existant | Partir d'un lien de modèle public | Rapide, mais aucun modèle n'a les forums avec étiquettes : tout serait à retoucher | Écartée |

## 5. Conception

### 5.1 Structure du serveur

Nom : **Broken Veil Protocol**. Icône : l'icône de l'application (dans `Flutter/`).

```
📢 BIENVENUE
  #règles                (lecture seule ; salon de règles du mode Communauté)
  #annonces              (salon d'annonces, lecture seule)
  #présentez-vous
🎯 TROUVER UNE PARTIE
  💬 cherche-partie      (forum ; étiquettes : Aix-en-Provence épinglée en tête, + 13 régions métropolitaines, Outre-mer)
  #organiser-une-partie
  🔊 Partie 1 · 🔊 Partie 2   (vocal, pour se coordonner pendant une partie)
🕵️ LE JEU
  #discussions · #stratégies · #photos-de-parties
🛠️ RETOURS & BUGS
  💬 bugs                (forum ; étiquettes : nouveau / confirmé / corrigé ; la version de l'app est demandée dans le modèle de publication)
  💬 idées               (forum ; réaction par défaut 👍 pour voter)
  #testeurs              (visible uniquement par le rôle Testeur : versions bêta, retours)
🔒 ÉQUIPE                (privé : Équipe + Modérateur)
  #modération            (salon de mises à jour du mode Communauté)
  #journal               (journaux de l'AutoMod)
```

Le message d'accueil de chaque forum explique comment publier : un fil par partie recherchée (ville, date, nombre de joueurs) ou par bug (version de l'application, téléphone, étapes, capture d'écran).

### 5.2 Rôles et permissions

| Rôle | Qui | Droits particuliers |
|---|---|---|
| Équipe | L'éditeur | Gestion du serveur |
| Modérateur | Bénévoles de confiance | Gérer les messages et les fils, exclure temporairement, voir 🔒 ÉQUIPE |
| Testeur | Attribué à la main | Voir #testeurs |
| Aix-en-Provence, + une par région | Choisi à l'arrivée | Aucun ; mentionnable, pour appeler les joueurs d'une zone |
| @everyone | Tous | Lecture partout sauf 🔒 et #testeurs ; écriture hors #règles et #annonces |

### 5.3 Arrivée des nouveaux membres

- Les nouveaux membres doivent accepter les règles avant d'écrire.
- Accueil intégré, avec une seule question : « Où jouez-vous ? » (Aix-en-Provence, les régions, Outre-mer). La réponse attribue le rôle de zone.
- **Pas de rôle Agent ou Rogue sur Discord** (décision de l'utilisateur) : un joueur change de camp d'une partie à l'autre, et c'est l'application qui le décide.
- Un guide du serveur renvoie vers #règles, cherche-partie et bugs.

**AutoMod :** blocage des liens d'invitation vers d'autres serveurs, filtre anti-spam de mentions, mots interdits courants. Les alertes vont dans #journal.

### 5.4 Le script et son exécution

- **Emplacement :** nouveau dossier `Discord/` dans le dépôt Abstergo-Chase, avec un `README.md` comme les autres sous-projets.
  - `serveur.json` : la description complète (rôles, catégories, salons, permissions, étiquettes, accueil, AutoMod).
  - `textes/*.md` : règles, accueil, descriptions et messages épinglés.
  - `setup.py` : le script.
- **Fonctionnement :** Python 3, appels directs à l'API REST de Discord (v10), sans connexion temps réel. Le script :
  - retrouve chaque élément par son nom, le crée s'il manque et le met à jour s'il diffère ;
  - ne supprime jamais rien sans une option explicite ;
  - publie ou modifie ses propres messages dans #règles et dans les forums ;
  - propose un mode `--dry-run` qui affiche les changements sans rien toucher.
- **Clé du bot :** elle est lue depuis la variable d'environnement `DISCORD_BOT_TOKEN`, jamais depuis un fichier versionné.
- **Où il tourne :** un workflow GitHub Actions `discord-setup.yml`, lancé à la main (workflow_dispatch), dans le dépôt Argoss84/Abstergo-Chase.
  - La clé du bot est un secret du dépôt.
  - L'identifiant du serveur est une variable du dépôt.
  - On peut aussi lancer le script en local (`python Discord/setup.py`) sur un poste qui a Python et un accès à Discord.
- **Droits du bot :** Gérer les rôles, Gérer les salons, Gérer le serveur, Gérer les messages, Envoyer des messages, Gérer les fils. Jamais Administrateur.

### 5.5 Étapes faites à la main, dans Chrome

1. Créer le serveur vide « Broken Veil Protocol » avec le compte Discord de l'utilisateur.
2. Créer l'application bot dans le portail développeur. L'**utilisateur** copie lui-même la clé dans le secret GitHub : la clé ne passe pas par Claude.
3. Inviter le bot sur le serveur avec les droits ci-dessus.
4. Lancer le workflow.
5. Faire les réglages que l'API n'expose pas de façon fiable : l'acceptation des règles (Member Verification) et, si l'appel échoue, l'activation du mode Communauté.
6. Une fois la structure en place, retirer au bot Gérer le serveur et Gérer les rôles. Le bot garde Envoyer des messages pour les futures annonces.

## 6. Ce qui reste à décider par le builder

- Les textes exacts (règles, accueil, descriptions), dans le ton et le glossaire de la section 3.
- Les couleurs des rôles.
- La liste précise des mots interdits de l'AutoMod.
- L'ordre et les emojis des salons.

## 7. Choix faits par Claude, à vérifier

- Un forum avec étiquettes plutôt qu'un salon par ville.
- L'exécution par GitHub Actions plutôt que sur le PC (aucun de mes environnements ne joint Discord ; pas besoin d'installer Python sous Windows).
- Les régions comme étiquettes et comme rôles, plutôt que les départements (13 + Outre-mer + Aix, sous la limite de 20 étiquettes).
- L'acceptation des règles à l'arrivée.
- Le bot sans droits d'administrateur, avec des droits réduits après l'installation.
