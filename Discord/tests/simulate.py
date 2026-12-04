"""Outils de test : un état de serveur vide et une application simulée des actions."""

import copy
import itertools

from bvp_discord.plan import ids_from_state, resolve_refs

GUILD_ID = "1000"
BOT_ID = "9000"


def empty_state():
    return {
        "guild": {"id": GUILD_ID, "features": ["COMMUNITY"], "icon": None,
                  "rules_channel_id": None, "public_updates_channel_id": None},
        "roles": [{"id": GUILD_ID, "name": "@everyone", "permissions": "0"}],
        "channels": [],
        "automod": [],
        "onboarding": {"prompts": [], "default_channel_ids": [], "enabled": False, "mode": 0},
        "bot_messages": {},
        "bot_id": BOT_ID,
    }


def simulate(state, actions):
    """Applique les actions à une copie de l'état, comme le ferait Discord."""
    state = copy.deepcopy(state)
    counter = itertools.count(5000)
    for a in actions:
        ids = ids_from_state(state)
        p = resolve_refs(copy.deepcopy(a.payload), ids)
        p.pop("id", None)
        if a.kind == "create_role":
            state["roles"].append(dict(p, id=str(next(counter))))
        elif a.kind == "update_role":
            role = next(r for r in state["roles"] if r["id"] == ids["@role:" + a.target])
            role.update(p)
        elif a.kind == "create_channel":
            tags = [dict(t, id=str(next(counter))) for t in p.pop("available_tags", [])]
            state["channels"].append(dict(p, id=str(next(counter)), available_tags=tags))
        elif a.kind == "update_channel":
            ch = next(c for c in state["channels"] if c["id"] == a.payload["id"])
            if "available_tags" in p:
                p["available_tags"] = [dict(t, id=t.get("id") or str(next(counter)))
                                       for t in p["available_tags"]]
            ch.update(p)
        elif a.kind == "community":
            state["guild"].update(p)
        elif a.kind in ("automod_create", "automod_update"):
            state["automod"] = [r for r in state["automod"] if r["name"] != p["name"]]
            state["automod"].append(dict(p, id=str(next(counter))))
        elif a.kind == "onboarding":
            for prompt in p["prompts"]:
                prompt.setdefault("id", str(next(counter)))
                for opt in prompt["options"]:
                    opt.setdefault("id", str(next(counter)))
                    name = opt.pop("emoji_name", None)
                    opt["emoji"] = {"id": None, "name": name}
            state["onboarding"] = p
        elif a.kind == "message":
            msgs = state["bot_messages"].setdefault(a.target, [])
            if p.get("message_id"):
                next(m for m in msgs if m["id"] == p["message_id"])["content"] = p["content"]
            else:
                msgs.append({"id": str(next(counter)), "content": p["content"]})
        elif a.kind == "icon":
            state["guild"]["icon"] = "hash"
    return state
