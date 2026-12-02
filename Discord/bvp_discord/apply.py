"""Lecture de l'état du serveur et application des actions du plan."""

import base64
import copy
import itertools
import time

from .plan import ids_from_state, resolve_refs, require_community

DISCORD_EPOCH_MS = 1420070400000


def fetch_state(api, guild_id, message_channels=()):
    g = f"/guilds/{guild_id}"
    guild = api.request("GET", g)
    require_community(guild)
    state = {
        "guild": guild,
        "roles": api.request("GET", g + "/roles"),
        "channels": api.request("GET", g + "/channels"),
        "automod": api.request("GET", g + "/auto-moderation/rules"),
        "onboarding": api.request("GET", g + "/onboarding"),
        "bot_id": api.request("GET", "/users/@me")["id"],
        "bot_messages": {},
    }
    for ch in state["channels"]:
        if ch["name"] in message_channels:
            msgs = api.request("GET", f"/channels/{ch['id']}/messages?limit=50") or []
            mine = [m for m in reversed(msgs) if m["author"]["id"] == state["bot_id"]]
            state["bot_messages"][ch["name"]] = mine
    return state


def _snowflakes():
    base = (int(time.time() * 1000) - DISCORD_EPOCH_MS) << 22
    return (str(base + i) for i in itertools.count())


def apply_plan(api, guild_id, actions, state, out=print):
    """Applique les actions dans l'ordre ; renvoie le nombre d'actions faites."""
    ids = ids_from_state(state)
    g = f"/guilds/{guild_id}"
    fresh = _snowflakes()
    for a in actions:
        out(f"Application : {a.kind} : {a.target}")
        try:
            p = resolve_refs(copy.deepcopy(a.payload), ids)
            if a.kind == "create_role":
                ids["@role:" + a.target] = api.request("POST", g + "/roles", p)["id"]
            elif a.kind == "update_role":
                api.request("PATCH", f"{g}/roles/{p.pop('id')}", p)
            elif a.kind == "create_channel":
                ids["@channel:" + a.target] = api.request("POST", g + "/channels", p)["id"]
            elif a.kind == "update_channel":
                api.request("PATCH", f"/channels/{p.pop('id')}", p)
            elif a.kind == "community":
                api.request("PATCH", g, p)
            elif a.kind == "automod_create":
                api.request("POST", g + "/auto-moderation/rules", p)
            elif a.kind == "automod_update":
                api.request("PATCH", f"{g}/auto-moderation/rules/{p.pop('id')}", p)
            elif a.kind == "onboarding":
                for prompt in p["prompts"]:
                    prompt.setdefault("id", next(fresh))
                    for opt in prompt["options"]:
                        opt.setdefault("id", next(fresh))
                api.request("PUT", g + "/onboarding", p)
            elif a.kind == "message":
                body = {"content": p["content"], "allowed_mentions": {"parse": []}}
                if p.get("message_id"):
                    api.request("PATCH", f"/channels/{p['channel_id']}/messages/{p['message_id']}", body)
                else:
                    api.request("POST", f"/channels/{p['channel_id']}/messages", body)
            elif a.kind == "icon":
                with open(p["path"], "rb") as f:
                    data = base64.b64encode(f.read()).decode()
                api.request("PATCH", g, {"icon": "data:image/png;base64," + data})
            else:
                raise ValueError(f"action inconnue : {a.kind}")
        except Exception:
            out(f"Action en échec : {a.kind} : {a.target}")
            raise
    return len(actions)
