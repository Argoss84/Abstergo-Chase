"""Calcul des écarts entre la description et l'état réel du serveur (sans appel réseau).

Les identifiants pas encore connus sont écrits sous forme de références :
"@everyone", "@bot", "@role:<nom>", "@channel:<nom>". resolve_refs les remplace
par les vrais identifiants au moment de l'application.
"""

import os
from dataclasses import dataclass, field

from .config import CHANNEL_TYPES, PERMISSIONS, effective_overwrites, iter_channels

CATEGORY = 4
ANNOUNCEMENT = CHANNEL_TYPES["announcement"]
FORUM = CHANNEL_TYPES["forum"]

INVITE_REGEX = r"discord(\.gg|(app)?\.com/invite)/"
AUTOMOD_TRIGGERS = {
    "invites": (1, {"regex_patterns": [INVITE_REGEX]}),
    "spam": (3, {}),
    "mention_spam": (5, {"mention_total_limit": 5}),
}
AUTOMOD_MESSAGES = {
    "invites": "Les liens d'invitation vers d'autres serveurs ne sont pas autorisés ici.",
    "spam": "Ce message ressemble à du spam.",
    "mention_spam": "Trop de mentions dans un seul message.",
}


class CommunityNotEnabled(ValueError):
    """Le propriétaire doit activer la Communauté dans Discord."""


def require_community(guild):
    if "COMMUNITY" not in guild.get("features", []):
        raise CommunityNotEnabled(
            "Activez la Communauté à la main (Paramètres › Activer la communauté), puis relancez")


@dataclass
class Action:
    kind: str
    target: str
    payload: dict = field(default_factory=dict)


def overwrite_bits(names):
    return str(sum(PERMISSIONS[n] for n in names))


def resolve_refs(obj, ids):
    """Remplace récursivement les références par les identifiants de `ids`."""
    if isinstance(obj, str):
        return ids.get(obj, obj)
    if isinstance(obj, list):
        return [resolve_refs(x, ids) for x in obj]
    if isinstance(obj, dict):
        return {k: resolve_refs(v, ids) for k, v in obj.items()}
    return obj


# --- Normalisation de l'état réel en références ------------------------------

def ids_from_state(state):
    """Références -> identifiants des éléments qui existent déjà."""
    ids = {"@everyone": state["guild"]["id"], "@bot": state["bot_id"]}
    for r in state["roles"]:
        if r["id"] != state["guild"]["id"]:
            ids["@role:" + r["name"]] = r["id"]
    for c in state["channels"]:
        ids["@channel:" + c["name"]] = c["id"]
    return ids


def _id_to_ref(state):
    refs = {state["guild"]["id"]: "@everyone", state["bot_id"]: "@bot"}
    for r in state["roles"]:
        if r["id"] != state["guild"]["id"]:
            refs[r["id"]] = "@role:" + r["name"]
    for c in state["channels"]:
        refs[c["id"]] = "@channel:" + c["name"]
    return refs


def _norm_overwrites(ows, refs=None):
    out = set()
    for o in ows or []:
        key = refs.get(o["id"], o["id"]) if refs else o["id"]
        if int(o["allow"]) or int(o["deny"]):
            out.add((key, str(o["allow"]), str(o["deny"])))
    return out


def _norm_tags(tags):
    return [(t["name"], t.get("emoji_name")) for t in tags or []]


def _channel_view(c, refs):
    """Champs comparés d'un salon (réel ou voulu), parent et permissions en références."""
    parent = c.get("parent_id")
    return {
        "type": c["type"],
        "parent": refs.get(parent, parent) if parent else None,
        "topic": c.get("topic") or "",
        "overwrites": _norm_overwrites(c.get("permission_overwrites"), refs),
        "tags": _norm_tags(c.get("available_tags")),
        "reaction": (c.get("default_reaction_emoji") or {}).get("emoji_name"),
    }


# --- Construction des éléments voulus ----------------------------------------

def _overwrites_payload(ows):
    out = []
    for key, rule in ows.items():
        ref = key if key in ("@everyone", "@bot") else "@role:" + key
        out.append({"id": ref, "type": 1 if key == "@bot" else 0,
                    "allow": overwrite_bits(rule.get("allow", [])),
                    "deny": overwrite_bits(rule.get("deny", []))})
    return out


def _role_payload(r):
    return {"name": r["name"], "color": r.get("color", 0), "hoist": r.get("hoist", False),
            "mentionable": r.get("mentionable", False),
            "permissions": overwrite_bits(r.get("permissions", []))}


def _category_payload(cat):
    return {"name": cat["name"], "type": CATEGORY,
            "permission_overwrites": _overwrites_payload(cat.get("overwrites", {}))}


def _channel_payload(cat, ch):
    p = {"name": ch["name"], "type": CHANNEL_TYPES[ch["type"]],
         "parent_id": "@channel:" + cat["name"],
         "permission_overwrites": _overwrites_payload(effective_overwrites(cat, ch))}
    topic = ch.get("texte") if ch["type"] == "forum" else ch.get("topic")
    if topic:
        p["topic"] = topic
    if ch.get("tags"):
        p["available_tags"] = [{"name": t["name"], "emoji_name": t.get("emoji")} for t in ch["tags"]]
    if ch.get("default_reaction"):
        p["default_reaction_emoji"] = {"emoji_name": ch["default_reaction"]}
    return p


def _desired_view(p):
    return _channel_view(p, {})


def _channel_actions(state, refs, items):
    actions = []
    for name, payload in items:
        parent_ref = payload.get("parent_id")
        existing = next((c for c in state["channels"]
                         if c["name"] == name
                         and (refs.get(c.get("parent_id")) if c.get("parent_id") else None) == parent_ref
                         and (c["type"] == CATEGORY) == (payload["type"] == CATEGORY)), None)
        if existing is None:
            actions.append(Action("create_channel", name, payload))
            continue
        if _channel_view(existing, refs) != _desired_view(payload):
            update = dict(payload, id=existing["id"])
            if existing["type"] == payload["type"]:
                del update["type"]  # Discord refuse un changement de type hors texte <-> annonce
            if "available_tags" in payload:
                known = {t["name"]: t["id"] for t in existing.get("available_tags") or []}
                update["available_tags"] = [dict(t, id=known[t["name"]]) if t["name"] in known else t
                                            for t in payload["available_tags"]]
            actions.append(Action("update_channel", name, update))
    return actions


def _automod_payload(rule):
    trigger_type, metadata = AUTOMOD_TRIGGERS[rule["kind"]]
    return {"name": rule["name"], "event_type": 1, "trigger_type": trigger_type,
            "trigger_metadata": metadata, "enabled": True,
            "actions": [
                {"type": 1, "metadata": {"custom_message": AUTOMOD_MESSAGES[rule["kind"]]}},
                {"type": 2, "metadata": {"channel_id": "@channel:" + rule["alert_channel"]}},
            ]}


def _automod_view(r, refs):
    actions = [(a["type"], refs.get((a.get("metadata") or {}).get("channel_id"),
                                    (a.get("metadata") or {}).get("channel_id")),
                (a.get("metadata") or {}).get("custom_message"))
               for a in r.get("actions", [])]
    meta = {k: v for k, v in (r.get("trigger_metadata") or {}).items()
            if k in ("regex_patterns", "mention_total_limit")}
    return (r["trigger_type"], meta, sorted(actions, key=str), r.get("enabled", True))


def _onboarding_payload(cfg, existing):
    ob = cfg["onboarding"]
    old = {p["title"]: p for p in existing.get("prompts", [])}
    prompts = []
    for pr in ob["prompts"]:
        prev = old.get(pr["title"], {})
        old_opts = {o["title"]: o["id"] for o in prev.get("options", [])}
        options = []
        for o in pr["options"]:
            opt = {"title": o["title"], "role_ids": ["@role:" + r for r in o.get("roles", [])],
                   "channel_ids": []}
            if o.get("emoji"):
                opt["emoji_name"] = o["emoji"]
            if o["title"] in old_opts:
                opt["id"] = old_opts[o["title"]]
            options.append(opt)
        prompt = {"type": 1, "title": pr["title"], "single_select": True, "required": True,
                  "in_onboarding": True, "options": options}
        if "id" in prev:
            prompt["id"] = prev["id"]
        prompts.append(prompt)
    return {"prompts": prompts, "default_channel_ids": ["@channel:" + n for n in ob["default_channels"]],
            "enabled": True, "mode": 0}


def _onboarding_view(ob, refs):
    def r(x):
        return refs.get(x, x)
    prompts = []
    for p in ob.get("prompts", []):
        opts = [(o["title"], o.get("emoji_name") or (o.get("emoji") or {}).get("name"),
                 tuple(sorted(r(i) for i in o.get("role_ids", []))),
                 tuple(sorted(r(i) for i in o.get("channel_ids", []))))
                for o in p.get("options", [])]
        prompts.append((p["title"], p.get("type"), p.get("single_select"), p.get("required"),
                        p.get("in_onboarding"), tuple(opts)))
    # Discord renvoie ces associations dans un ordre indépendant de la configuration.
    return (prompts, sorted(r(i) for i in ob.get("default_channel_ids", [])),
            ob.get("enabled"), ob.get("mode", 0))


# --- Plan --------------------------------------------------------------------

def build_plan(cfg, state):
    """Liste ordonnée des actions qui mettent le serveur en conformité avec cfg."""
    require_community(state["guild"])
    refs = _id_to_ref(state)
    actions = []

    roles = {r["name"]: r for r in state["roles"]}
    for r in cfg["roles"]:
        want = _role_payload(r)
        have = roles.get(r["name"])
        if have is None:
            actions.append(Action("create_role", r["name"], want))
        elif any(str(have.get(k)) != str(v) for k, v in want.items()):
            actions.append(Action("update_role", r["name"], dict(want, id=have["id"])))

    categories = [(c["name"], _category_payload(c)) for c in cfg["categories"]]
    before, after = [], []
    for cat, ch in iter_channels(cfg):
        (before if ch.get("community") else after).append((ch["name"], _channel_payload(cat, ch)))
    actions += _channel_actions(state, refs, categories)
    actions += _channel_actions(state, refs, before)

    rules = next(ch["name"] for _, ch in iter_channels(cfg) if ch.get("community") == "rules")
    updates = next(ch["name"] for _, ch in iter_channels(cfg) if ch.get("community") == "updates")
    g = state["guild"]
    if (refs.get(g.get("rules_channel_id")) != "@channel:" + rules
            or refs.get(g.get("public_updates_channel_id")) != "@channel:" + updates):
        actions.append(Action("community", "serveur", {
            "features": sorted(set(g.get("features", [])) | {"COMMUNITY"}),
            "verification_level": 1, "explicit_content_filter": 2,
            "default_message_notifications": 1,
            "rules_channel_id": "@channel:" + rules,
            "public_updates_channel_id": "@channel:" + updates,
            "preferred_locale": "fr"}))

    actions += _channel_actions(state, refs, after)

    existing_rules = {r["name"]: r for r in state["automod"]}
    for rule in cfg.get("automod", []):
        want = _automod_payload(rule)
        have = existing_rules.get(rule["name"])
        if have is None:
            actions.append(Action("automod_create", rule["name"], want))
        elif _automod_view(have, refs) != _automod_view(want, {}):
            actions.append(Action("automod_update", rule["name"], dict(want, id=have["id"])))

    want_ob = _onboarding_payload(cfg, state["onboarding"])
    if _onboarding_view(state["onboarding"], refs) != _onboarding_view(want_ob, {}):
        actions.append(Action("onboarding", "accueil", want_ob))

    for cat, ch in iter_channels(cfg):
        if ch["type"] == "forum" or not ch.get("texte"):
            continue
        mine = state["bot_messages"].get(ch["name"], [])
        if any(m["content"] == ch["texte"] for m in mine):
            continue
        payload = {"channel_id": "@channel:" + ch["name"], "content": ch["texte"]}
        if mine:
            payload["message_id"] = mine[0]["id"]
        actions.append(Action("message", ch["name"], payload))

    if cfg.get("icon") and os.path.isfile(cfg["icon"]) and not g.get("icon"):
        actions.append(Action("icon", "serveur", {"path": cfg["icon"]}))
    return actions
