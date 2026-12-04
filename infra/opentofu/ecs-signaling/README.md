# OpenTofu ECS Signaling

Déploie le conteneur de signalisation sur ECS Fargate derrière un NLB **mono-AZ** avec une EIP statique (`35.181.228.185`). Le coturn (`turn_backend_instance_id`) est exposé sur le **même** EIP en TCP/UDP 3478.

Le `desired_count` runtime est géré par `hibernate-controller` (`lifecycle.ignore_changes`).

## Prérequis

- OpenTofu (`tofu --version`)
- AWS CLI authentifié (`aws login`, région `eu-west-3`)
- Image ECR `abstergo/signaling:platform-20261203`
- VPC / subnet / SG des tâches déjà existants

## Setup

1. Copier `terraform.tfvars.example` vers `terraform.tfvars` si besoin.
2. `nlb_subnet_id` et `subnet_ids` doivent être **la même AZ** (NLB mono-AZ).
3. Garder `signaling_listener_port = 80` pour la compatibilité des anciennes versions. Les nouvelles versions utilisent TLS 443.
4. `turn_backend_instance_id` = instance coturn du stack `voice-turn`.

L’instance coturn est déjà enregistrée sur le target group 3478. Ce n’est pas une ressource OpenTofu (le provider AWS 5.x ne l’importe pas). Si le target group est recréé :

```bash
aws elbv2 register-targets --target-group-arn <arn> --targets Id=<instance-id>,Port=3478
```

## Deploy

```bash
cd infra/opentofu/ecs-signaling
tofu init
tofu plan
tofu apply
```

## Outputs

```bash
tofu output public_eip
tofu output socket_base_url
tofu output turn_urls_via_shared_eip
```

Côté app : `https://signaling.brokenveilprotocol.fr` (HTTPS/WSS, TLS 1.2/1.3). Le NLB termine TLS sur le port 443 et transmet au groupe de cibles de signalisation existant. Les nouvelles versions ne doivent pas revenir à HTTP en cas d’erreur. Le relais vocal conserve la même EIP, pas l’IP publique de l’EC2 ; le média WebRTC reste chiffré.

Dans la zone DNS o2switch de `brokenveilprotocol.fr`, conserver le CNAME `signaling` vers le DNS du NLB et le CNAME de validation retourné par `tofu output signaling_certificate_dns_validation`. Ce dernier permet le renouvellement automatique du certificat ACM en `eu-west-3`. Aucun identifiant cPanel n’est nécessaire dans OpenTofu.

## Nouvelle image

Changer `image_tag` dans `terraform.tfvars`, puis `tofu apply`.

## Plateforme joueurs MySQL

La version `platform-20261203` utilise les tickets de connexion délivrés par `https://brokenveilprotocol.fr/player-api` et persiste les sessions, manches et résultats dans MySQL sur o2switch. Le client mobile doit être en version 1.0.20 ou ultérieure. Les trois secrets de service sont chargés depuis SSM SecureString ; aucun secret ne figure dans les fichiers Terraform.

La portée `bvp-production` admet un seul serveur actif. Le déploiement ECS arrête la tâche précédente avant de restaurer les instantanés afin d’éviter deux écrivains concurrents. Une interruption courte pendant ce remplacement est attendue. Les diagnostics sont envoyés à `https://elysium-expertise.com/abstergo-errors/api/diagnostics/server`.
