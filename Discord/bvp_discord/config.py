"""Chargement et validation de la description du serveur (serveur.json)."""

import json
import os

PERMISSIONS = {
    "MANAGE_CHANNELS": 1 << 4,
    "MANAGE_GUILD": 1 << 5,
    "ADD_REACTIONS": 1 << 6,
    "VIEW_CHANNEL": 1 << 10,
    "SEND_MESSAGES": 1 << 11,
    "MANAGE_MESSAGES": 1 << 13,
    "READ_MESSAGE_HISTORY": 1 << 16,
    "MANAGE_ROLES": 1 << 28,
    "MANAGE_THREADS": 1 << 34,
    "CREATE_PUBLIC_THREADS": 1 << 35,
    "SEND_MESSAGES_IN_THREADS": 1 << 38,
    "MODERATE_MEMBERS": 1 << 40,
    # Connus pour produire un message d'erreur clair, jamais accordés au bot.
    "ADMINISTRATOR": 1 << 3,
}

BOT_PERMISSIONS = {
    "VIEW_CHANNEL", "SEND_MESSAGES", "READ_MESSAGE_HISTORY", "MANAGE_MESSAGES",
    "MANAGE_THREADS", "MANAGE_CHANNELS", "MANAGE_ROLES", "MANAGE_GUILD",
    "MODERATE_MEMBERS", "CREATE_PUBLIC_THREADS", "SEND_MESSAGES_IN_THREADS",
    "ADD_REACTIONS",
}

CHANNEL_TYPES = {"text": 0, "voice": 2, "announcement": 5, "forum": 15}
ROLES_INTERDITS = {"agent", "agents", "rogue", "rogues"}
SPECIAL_KEYS = {"@everyone", "@bot"}
MAX_TAGS = 20
MAX_TOPIC = 1024
MAX_GUIDELINES = 4096
MAX_MESSAGE = 2000
MIN_DEFAULT_CHANNELS = 7
MIN_WRITABLE_DEFAULTS = 5


def load_config(path):
    """Charge serveur.json et remplace chaque chemin "texte" par le contenu du fichier."""
    base = os.path.dirname(os.path.abspath(path))
    with open(path, encoding="utf-8") as f:
        cfg = json.load(f)
    for cat in cfg["categories"]:
        for ch in cat["channels"]:
            if "texte" in ch:
                with open(os.path.join(base, ch["texte"]), encoding="utf-8") as f:
                    ch["texte"] = f.read().strip()
    if cfg.get("icon"):
        cfg["icon"] = os.path.join(base, cfg["icon"])
    return cfg


def iter_channels(cfg):
    for cat in cfg["categories"]:
        for ch in cat["channels"]:
            yield cat, ch


def effective_overwrites(cat, ch):
    """Permissions de la catégorie, complétées ou remplacées rôle par rôle par celles du salon."""
    merged = {k: dict(v) for k, v in cat.get("overwrites", {}).items()}
    merged.update({k: dict(v) for k, v in ch.get("overwrites", {}).items()})
    return merged


def _check_perms(perms, where, errors):
    for p in perms:
        if p not in PERMISSIONS:
            errors.append(f"{where} : droit inconnu {p}")
        elif p not in BOT_PERMISSIONS:
            errors.append(f"{where} : le droit {p} ne fait pas partie des droits du bot")


def _writable(cat, ch):
    ow = effective_overwrites(cat, ch).get("@everyone", {})
    return ch["type"] != "voice" and not {"SEND_MESSAGES", "VIEW_CHANNEL"} & set(ow.get("deny", []))


def validate(cfg):
    """Renvoie la liste des erreurs (en français) ; vide si la description est valide."""
    errors = []
    role_names = [r["name"] for r in cfg["roles"]]
    for r in cfg["roles"]:
        if r["name"].lower() in ROLES_INTERDITS:
            errors.append(f"Rôle interdit : {r['name']} (le camp se choisit dans l'application)")
        _check_perms(r.get("permissions", []), f"Rôle {r['name']}", errors)
    for dup in {n for n in role_names if role_names.count(n) > 1}:
        errors.append(f"Nom de rôle en double : {dup}")
    known = set(role_names) | SPECIAL_KEYS

    names = [c["name"] for c in cfg["categories"]] + [ch["name"] for _, ch in iter_channels(cfg)]
    for dup in sorted({n for n in names if names.count(n) > 1}):
        errors.append(f"Nom de salon ou de catégorie en double : {dup}")

    def check_overwrites(ows, where):
        for role, rule in ows.items():
            if role not in known:
                errors.append(f"{where} : rôle inconnu {role}")
            _check_perms(rule.get("allow", []) + rule.get("deny", []), where, errors)

    by_name = {}
    for cat in cfg["categories"]:
        check_overwrites(cat.get("overwrites", {}), f"Catégorie {cat['name']}")
    for cat, ch in iter_channels(cfg):
        by_name[ch["name"]] = (cat, ch)
        where = f"Salon {ch['name']}"
        if ch["type"] not in CHANNEL_TYPES:
            errors.append(f"{where} : type inconnu {ch['type']}")
            continue
        check_overwrites(ch.get("overwrites", {}), where)
        if len(ch.get("topic", "")) > MAX_TOPIC:
            errors.append(f"{where} : sujet trop long (1024 caractères au plus)")
        texte = ch.get("texte", "")
        if ch["type"] == "forum":
            if "topic" in ch and texte:
                errors.append(f"{where} : un forum a soit un sujet, soit un texte de consignes")
            if len(texte) > MAX_GUIDELINES:
                errors.append(f"{where} : consignes trop longues (4096 caractères au plus)")
            if len(ch.get("tags", [])) > MAX_TAGS:
                errors.append(f"{where} : {len(ch['tags'])} étiquettes, 20 au plus")
        else:
            ows = effective_overwrites(cat, ch)
            if texte and "SEND_MESSAGES" in ows.get("@everyone", {}).get("deny", []) \
                    and "SEND_MESSAGES" not in ows.get("@bot", {}).get("allow", []):
                errors.append(f"{where} : le bot doit avoir SEND_MESSAGES pour y publier son texte")
            if len(texte) > MAX_MESSAGE:
                errors.append(f"{where} : message trop long (2000 caractères au plus)")
            if ch.get("tags"):
                errors.append(f"{where} : seuls les forums ont des étiquettes")

    defaults = cfg.get("onboarding", {}).get("default_channels", [])
    for n in defaults:
        if n not in by_name:
            errors.append(f"Accueil : salon par défaut inconnu {n}")
    if len(defaults) < MIN_DEFAULT_CHANNELS:
        errors.append(f"Accueil : {len(defaults)} salons par défaut, 7 au moins")
    writable = [n for n in defaults if n in by_name and _writable(*by_name[n])]
    if len(writable) < MIN_WRITABLE_DEFAULTS:
        errors.append(f"Accueil : {len(writable)} salons par défaut ouverts à l'écriture, 5 au moins")
    for prompt in cfg.get("onboarding", {}).get("prompts", []):
        for opt in prompt["options"]:
            for role in opt.get("roles", []):
                if role not in role_names:
                    errors.append(f"Accueil : rôle inconnu {role}")

    community = [ch.get("community") for _, ch in iter_channels(cfg) if ch.get("community")]
    if sorted(community) != ["rules", "updates"]:
        errors.append("Communauté : il faut exactement un salon de règles et un salon de mises à jour")
    for rule in cfg.get("automod", []):
        if rule["alert_channel"] not in by_name:
            errors.append(f"AutoMod {rule['name']} : salon d'alerte inconnu {rule['alert_channel']}")
    return errors
