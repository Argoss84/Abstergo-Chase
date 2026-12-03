# Déployer la plateforme sur o2switch

## Raccordement mobile préparé le 2 décembre 2026

La configuration Android 1.0.18 (19) cible
`https://brokenveilprotocol.fr/player-api`. L’API et son compte SQL dédié ont été
déployés avec l’accord explicite d’Alexandre le 2 décembre. Le préfixe cPanel a été
corrigé le 3 décembre : `/health` répond 200 et les profils anonymes sont refusés
avec 401. Le code exécuté correspond à celui du dépôt (empreinte vérifiée).
Le 3 décembre, l’APK extrait du bundle signé a validé sur un émulateur isolé la
connexion Cognito, la lecture et la modification du profil en production, sa
relecture après redémarrage du processus, puis la suppression du seul compte de
contrôle. L’absence de ce compte dans Cognito a été vérifiée et ses identifiants
locaux temporaires ont été effacés. Ces vérifications couvrent les profils ; la
persistance des parties par le serveur de signalisation reste distincte.
La base déjà importée est
`yugo5493_broken_veil` ; la copie SQL seule ne fournit aucun endpoint mobile.

Le paquet `Flutter/build/BrokenVeilProtocol-player-api-1.0.18.zip` contient
le runtime Node.js et ses dépendances JavaScript verrouillées, sans secret SQL.
Le décompresser dans `/home/yugo5493/bvp-player-api`, hors de la racine publique,
et créer une application Node.js 22, mode production, fichier `app.cjs`, sur
`brokenveilprotocol.fr/player-api`.

Définir `PASSENGER=true`, `APP_BASE_PATH=/player-api`, `NODE_ENV=production`, `TRUST_PROXY=1`,
`DATABASE_HOST=localhost`, `DATABASE_PORT=3306`, `DATABASE_NAME=yugo5493_broken_veil`,
`DATABASE_SSL=false`, `COGNITO_ISSUER=https://cognito-idp.eu-west-3.amazonaws.com/eu-west-3_UsmMc4F3e`
et `COGNITO_AUDIENCE=5i7coe0slu9oju2kq7c9ctb2hl`.
Les variables `DATABASE_USER` et `DATABASE_PASSWORD` restent exclusivement sur
l’hébergement. Ne pas réutiliser le compte de lecture seule de la vitrine.

La base importée doit contenir les six migrations fournies. Avec
`MIGRATE_ON_START=false`, le démarrage vérifie leur présence sans DDL ; le compte
SQL d’exécution peut se limiter à SELECT, INSERT, UPDATE et DELETE sur cette base.
Appliquer toute migration manquante séparément avec un compte habilité avant
de démarrer l’API. Ne pas remplacer ni réimporter les données existantes.

Après déploiement : vérifier `/player-api/health`, le refus des appels anonymes
sur `/player-api/api/users/me`, puis synchroniser un compte Cognito de test et
vérifier la lecture et la mise à jour du profil. Les flux Android de profils sont
raccordés ici ; la persistance des prochaines parties par la signalisation
nécessite aussi son raccordement décrit plus bas.

## Base métier

1. Dans cPanel, créer une base MySQL et un utilisateur dédié. cPanel ajoute le préfixe du compte aux deux noms. Conserver le moteur InnoDB.
2. Créer une application Node.js 22 sous un domaine HTTPS, avec ServerBDD comme racine hors de public_html et app.cjs comme fichier de démarrage.
3. Installer les dépendances. Définir les variables de env.template dans cPanel, avec PASSENGER=true, DATABASE_HOST=localhost et les noms préfixés. Renseigner la région, le pool et le même client Cognito que Flutter.
4. Donner des valeurs aléatoires distinctes aux jetons SIGNALING_INTERNAL_TOKEN et PLATFORM_ADMIN_TOKEN. Les migrations démarrent avec l’application. GET /health doit retourner le statut ok.

Cette installation initialise une base neuve. Les migrations sont numérotées et leur exécution reprend après une interruption. MySQL 8.4 est la version testée en local. Sur l’hébergement, confirmer le moteur et sa version avec SELECT VERSION().

## Signalisation

Définir BDD_URL sur l’origine HTTPS de ServerBDD, SIGNALING_INTERNAL_TOKEN sur le même secret et REQUIRE_PLAYER_PLATFORM=true. Une portée SIGNALING_PERSISTENCE_SCOPE par serveur de jeu logique conserve les salons et les manches. Garder une seule instance active par portée. Les sauvegardes en cours de partie remplacent le dernier état connu. Le démarrage d’une manche enregistre son état initial avec la partie.

Les actions Socket.IO admin utilisent un jeton SIGNALING_ADMIN_TOKEN distinct, fourni par le monitoring dans auth.adminToken.

Le domaine Flutter SIGNALING_PRODUCTION_URL doit passer par HTTPS avec WebSocket activé. Le mobile demande un ticket court à l’API du compte pour chaque connexion. Le jeton Cognito reste sur le canal HTTPS de l’API.

La base est lue localement depuis l’application Node.js o2switch. La signalisation hébergée ailleurs communique avec cette API en HTTPS. [Accès SQL distant o2switch](https://faq.o2switch.fr/cpanel/bases-de-donnees/mysql-distant/)

## Google Play et publicités

Créer un abonnement et un plan de base sur la piste bêta. Renseigner PLAY_SUBSCRIPTION_PRODUCT_ID et PLAY_SUBSCRIPTION_BASE_PLAN_ID. Donner au compte de service l’accès à l’Android Publisher API pour le package PLAY_PACKAGE_NAME, puis renseigner PLAY_CLIENT_EMAIL et PLAY_PRIVATE_KEY. Le serveur vérifie le compte de jeu et confirme l’achat auprès de Google Play.

Faire pointer une souscription push Pub/Sub authentifiée sur /api/billing/play/notifications. Renseigner l’audience exacte du JWT et l’adresse du compte d’envoi via PLAY_PUBSUB_PUSH_AUDIENCE et PLAY_PUBSUB_PUSH_EMAIL. Tester paiement, restauration, annulation et révocation sur la piste de test. [Cycle de vie Google Play](https://developer.android.com/google/play/billing/lifecycle/subscriptions)

Pour les publicités Android, définir ADMOB_APP_ID dans les propriétés Gradle et ADMOB_BANNER_ID dans les variables Dart. Configurer le formulaire UMP. L’offre payante active retire la bannière après vérification du droit. Tester la piste bêta avec des appareils et unités publicitaires de test.

La version initiale des règles d’hébergement laisse les plafonds facultatifs. Pour les activer, ajouter une version à app_config_versions pour la clé hosting et renseigner free_daily_rounds et premium_daily_rounds. Le compteur porte sur les manches démarrées par l’hôte pendant le jour UTC. premium_settings accepte un objet par clé de la configuration de manche avec free_max ou free_values et, facultativement, feature. La valeur par défaut du code de droit est advanced_lobby_settings.

## Compilation Flutter

Dans config/cognito.release.json, renseigner SERVERBDD_PRODUCTION_URL et SIGNALING_PRODUCTION_URL avec les domaines HTTPS. Autoriser le scope aws.cognito.signin.user.admin sur le client Hosted UI si la suppression du compte est activée. Ajouter les variables de collecte du fichier config/error-reporting.production.example.json selon l’hébergement.

Lancer les builds depuis Flutter avec --dart-define-from-file=config/cognito.release.json. Les secrets du serveur et de Google Play restent dans les variables serveur.
