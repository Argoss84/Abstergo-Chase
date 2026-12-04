# Broken Veil Protocol — Android

Application Flutter, paquet Android `com.brokenveilprotocol.app`.

## Comptes pour la bêta

La connexion propose la création d’un compte avec nom de joueur, e-mail et mot
de passe de 8 caractères minimum. Le compte reste inaccessible jusqu’à la
confirmation du code reçu par e-mail. Le code peut être renvoyé ; un parcours
« Mot de passe oublié » permet de récupérer un compte dont l’e-mail est confirmé.
Un nom de joueur ne contient pas `@`, car le pool Cognito utilise l’e-mail comme
alias de connexion. La connexion accepte ensuite le nom de joueur ou cet e-mail.

Les sessions sont conservées dans le stockage sécurisé du système. Les anciens
jetons sont migrés depuis SharedPreferences puis retirés de ces préférences.
Les jetons expirés sont renouvelés avec le refresh token ; une révocation impose
une nouvelle connexion. Aucun secret de client Cognito ne doit être embarqué.

Le script `../infra/scripts/configure_cognito_beta.py` lit les réglages existants,
préserve les champs configurables et vérifie les modifications. Il conserve les
anciens callbacks et ajoute ceux de l’application mobile :

```powershell
aws login --region eu-west-3
python ../infra/scripts/configure_cognito_beta.py
python ../infra/scripts/configure_cognito_beta.py --apply
```

Le mode par défaut ne modifie rien. La connexion Google n’est pas activée : le
client AWS utilise actuellement uniquement le fournisseur `COGNITO`.

La configuration `config/cognito.release.json` utilise l’API MySQL o2switch
`https://brokenveilprotocol.fr/player-api` pour synchroniser le compte et lire
ou modifier le profil joueur. L’API doit être déployée et configurée comme décrit
dans `../ServerBDD/DEPLOY.md` avant de distribuer le bundle qui l’utilise.
L’application transmet son jeton Cognito en HTTPS ; les identifiants SQL restent
sur le serveur. Cette configuration s’applique aussi aux APK debug construits
avec ce fichier. Une URL explicitement vide désactive les profils sans envoyer
de jeton vers le serveur local.

Le bouton **Mon compte → Supprimer mon compte** demande une confirmation.
L’API supprime le compte Cognito et les données de profil, préférences et relations,
puis anonymise l’identité associée aux historiques partagés. Après succès,
l’application efface sa session locale. En cas d’échec, elle garde la session
pour permettre une nouvelle tentative. Les diagnostics transmis restent soumis
à la procédure de suppression des journaux.

L’envoi d’e-mails utilise encore `COGNITO_DEFAULT`. Vérifier les
[quotas AWS](https://docs.aws.amazon.com/cognito/latest/developerguide/quotas.html)
et configurer SES si le volume de la bêta dépasse la capacité de cet envoi.

## Données de jeu persistantes

La version 1.0.20 utilise l’API o2switch pour les préférences, les préréglages de
salon, les amis et blocages, l’historique des manches, les résultats et la
progression. La signalisation demande un ticket court pour chaque connexion
HTTPS/WSS ; les jetons SQL et les secrets internes ne sont pas embarqués.
Un changement de session de jeu sur un autre appareil invalide la précédente.

Les écrans « Mes parties », « Amis », « Progression et bonus » et « Abonnement »
sont accessibles depuis « Mon compte ». Le catalogue Google Play reste vide
tant qu’un produit, un plan et la vérification serveur ne sont pas configurés ;
aucun achat réel n’est activé par ce raccordement. Les annonces restent en mode test.

## Publicités AdMob

Une bannière adaptative Android est affichable en bas du menu d’accueil. Le SDK
n’est initialisé qu’après une déclaration de tranche d’âge de 16 ans ou plus,
la mise à jour du consentement UMP et un résultat positif
de `canRequestAds`. Une panne publicitaire laisse le jeu utilisable. Les réglages
offrent l’accès aux choix publicitaires, et une modification retire l’ancienne
bannière avant de demander une annonce avec le nouveau consentement.

Le choix de tranche d’âge est proposé automatiquement au démarrage, avant la
connexion et les autorisations de partie. À partir de 16 ans, UMP actualise le
consentement et ouvre automatiquement le formulaire Google lorsqu’il est requis.
Un consentement déjà à jour ne provoque pas une nouvelle fenêtre à chaque
ouverture. Le choix d’âge de la session est conservé à la première connexion,
puis réinitialisé lors d’une déconnexion ou d’un changement de compte. En cas
d’échec du chargement, l’écran propose Réessayer ou Continuer sans publicité.

Le jeu est réservé aux personnes de **13 ans et plus** ; cette déclaration est
requise dans le formulaire d’inscription. Les joueurs de 13 à 15 ans et les
personnes n’ayant pas renseigné leur tranche d’âge n’appellent ni UMP ni AdMob.
Ce choix reste en mémoire, est réinitialisé lors d’un changement de compte et
peut être corrigé dans les paramètres. Aucune date de naissance n’est collectée.
Les demandes éligibles sont non personnalisées, de catégorie maximale PG, avec
le traitement protecteur `AgeRestrictedTreatment.teen` pour tous les joueurs.

Sans option, les publicités restent désactivées. **`config/ads.beta.json`** active
le véritable ID d’application AdMob pour recevoir son message de consentement,
avec une **unité de bannière de test Google**, y compris dans un build release.
`config/ads.test.json` reste disponible pour la démonstration Google générique.
Les builds debug utilisent toujours les unités de test. Elles ne génèrent aucun
revenu. L’intégration publicitaire iOS reste désactivée.

```powershell
.\scripts\prepare_android.ps1
flutter run --dart-define-from-file=config/cognito.release.json --dart-define-from-file=config/ads.beta.json
flutter build appbundle --release --dart-define-from-file=config/cognito.release.json --dart-define-from-file=config/ads.beta.json
```

L’AAB courant est **`build/app/outputs/bundle/release/app-release.aab`**. D’anciens
AAB renommés peuvent être présents dans ce répertoire ; contrôler la date et la
version du fichier utilisé. Une clé d’upload réelle (`android/key.properties` et
`android/upload-keystore.jks`, non versionnés) est requise pour le bundle Play.

### Configuration AdMob vérifiée le 25 novembre 2026

Application Android **Broken Veil Protocol** ; bannière **Menu accueil - Bannière adaptative** :

- ID d’application : `ca-app-pub-3109481802664666~5759099184`.
- ID de bannière : `ca-app-pub-3109481802664666/5156463957`.
- Message **Broken Veil Protocol - Consentement Europe** publié : français par
  défaut, anglais supplémentaire, bouton Refuser activé dans toutes les régions
  du message. La liste de partenaires du compte inclut Google Advertising Products.

`config/ads.production.json` contient ces identifiants avec les annonces réelles.
Utiliser ce fichier à la place d’`ads.beta.json` uniquement après validation sur
téléphone, association de la fiche Play et vérifications AdMob. Les identifiants
AdMob sont publics, ce ne sont pas des secrets. L’exemple aux valeurs fictives
reste fourni et échoue volontairement à la validation du build de production.

La propagation d’un nouveau message AdMob peut prendre une heure. La création
des identifiants et la publication du consentement ne garantissent pas encore
la diffusion ou les revenus : l’examen de l’application et la validation
`app-ads.txt` restent liés à la fiche de téléchargement publique.

### Liens publics pour l’application et Play Console

Éditeur : **Elysium Solutions Group**, contact public
**contact@elysium-solutions-group.com**. Âge minimum : **13 ans**.

- [Site développeur](https://broken-veil-protocol.elysium-solu-6936.chatgpt.site/)
- [Politique de confidentialité](https://broken-veil-protocol.elysium-solu-6936.chatgpt.site/privacy.html)
- [Demande de suppression de compte et de données](https://broken-veil-protocol.elysium-solu-6936.chatgpt.site/account-deletion.html)
- [app-ads.txt](https://broken-veil-protocol.elysium-solu-6936.chatgpt.site/app-ads.txt)

Le code du site se trouve dans `../sites/broken-veil-protocol-privacy` avec son
identifiant Sites persistant. Réutiliser ce site lors des mises à jour. Ajouter
son URL comme site développeur sur la fiche Play pour permettre l’exploration
du fichier app-ads.txt par AdMob. Les pages sont publiques et sans authentification.

[Ajouter une application](https://support.google.com/admob/answer/9989980?hl=fr)
· [Retrouver les identifiants](https://support.google.com/admob/answer/7356431?hl=fr)
· [Consentement Flutter](https://developers.google.com/admob/flutter/privacy)
· [Annonces de test](https://developers.google.com/admob/flutter/banner)

## Vérification avant dépôt Play

```powershell
flutter analyze --no-pub
flutter test --no-pub
```

Sur Windows, `scripts/prepare_android.ps1` régénère les plugins Android sans
demander les liens symboliques des runners de bureau. Son réglage ne s’applique
qu’à cette commande. Une ancienne liste de plugins peut sinon compiler tout en
produisant `MissingPluginException` à la connexion. La compilation Android vérifie
maintenant l’enregistrement du stockage sécurisé, d’AdMob et des liens.

Le test natif suivant doit être exécuté sur Android après un changement de plugins.
Il écrit, relit puis supprime une donnée de test isolée dans le stockage sécurisé
et vérifie les canaux natifs AdMob/liens, sans compte Cognito ni annonce réelle :

```powershell
flutter test --no-pub integration_test/android_plugins_test.dart -d emulator-5554
```

Pour vérifier sur émulateur que le véritable message AdMob est disponible et
que son formulaire se charge, sans afficher ni accepter le formulaire :

```powershell
flutter test --no-pub integration_test/consent_configuration_test.dart -d emulator-5554 --dart-define-from-file=config/ads.beta.json
```

La géographie EEE simulée est limitée à ce test. Les décisions enregistrées ne
sont pas réinitialisées. Réinstaller ensuite l’APK normal pour reprendre le jeu.

Les tests couvrent inscription, confirmation, récupération, concurrence des
requêtes, migration des sessions, renouvellement et consentement publicitaire.
Un aperçu des formulaires peut être généré avec :

```powershell
flutter test --no-pub test/features/auth/presentation/account_access_page_test.dart --dart-define=SAVE_BETA_PREVIEWS=true
```

Avant la publication, réaliser une inscription avec une vraie boîte e-mail puis
la confirmation, la connexion et la récupération sur téléphone. Valider aussi
les annonces de test et le consentement sur Android. Renseigner les liens publics
ci-dessus dans Play Console et compléter Sécurité
des données, public cible, présence de publicité, classification, accès de revue
et déclarations GPS/micro/services de premier plan dans Play Console. Contrôler
la signature, l’API cible et les bibliothèques natives 16 Ko de l’AAB retenu.
La préparation locale ne publie pas l’application sur Google Play.

[Suppression des comptes — Google Play](https://support.google.com/googleplay/android-developer/answer/13327111)
