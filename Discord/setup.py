"""Construit ou met à jour le serveur Discord de Broken Veil Protocol.

Usage : DISCORD_BOT_TOKEN=... DISCORD_GUILD_ID=... python setup.py [--dry-run] [--config serveur.json]
"""

import argparse
import json
import os
import sys

from bvp_discord.api import DiscordAPI, DiscordError
from bvp_discord.apply import apply_plan, fetch_state
from bvp_discord.config import iter_channels, load_config, validate
from bvp_discord.plan import build_plan, _onboarding_payload, CommunityNotEnabled

DEFAULT_CONFIG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "serveur.json")


def _compte(n, verbe):
    return f"{n} changement {verbe}" if n <= 1 else f"{n} changements {verbe}s"


def main(argv=None, api_factory=DiscordAPI, env=None, out=print):
    env = os.environ if env is None else env
    parser = argparse.ArgumentParser(description="Serveur Discord de Broken Veil Protocol")
    parser.add_argument("--dry-run", action="store_true", help="affiche les changements sans les faire")
    parser.add_argument("--onboarding-diagnostics", action="store_true",
                        help="affiche l'accueil lu et voulu, sans identifiant de connexion")
    parser.add_argument("--config", default=DEFAULT_CONFIG)
    args = parser.parse_args(argv)

    cfg = load_config(args.config)
    errors = validate(cfg)
    if errors:
        out("Description invalide :")
        for e in errors:
            out("  - " + e)
        return 1

    token, guild_id = env.get("DISCORD_BOT_TOKEN"), env.get("DISCORD_GUILD_ID")
    for name, value in (("DISCORD_BOT_TOKEN", token), ("DISCORD_GUILD_ID", guild_id)):
        if not value:
            out(f"{name} manquant : définissez-le dans l'environnement (secret ou variable du dépôt).")
            return 2

    try:
        api = api_factory(token)
        texts = [ch["name"] for _, ch in iter_channels(cfg) if ch.get("texte") and ch["type"] != "forum"]
        state = fetch_state(api, guild_id, texts)
        if args.onboarding_diagnostics:
            out("Accueil lu : " + json.dumps(state["onboarding"], ensure_ascii=False, sort_keys=True))
            out("Accueil voulu : " + json.dumps(_onboarding_payload(cfg, state["onboarding"]),
                                             ensure_ascii=False, sort_keys=True))
        actions = build_plan(cfg, state)
        for a in actions:
            out(f"  • {a.kind} : {a.target}")
        out(_compte(len(actions), "prévu"))
        if args.dry_run or not actions:
            return 0
        done = apply_plan(api, guild_id, actions, state, out=out)
        out(_compte(done, "appliqué"))
        return 0
    except CommunityNotEnabled as err:
        out(str(err))
        return 4
    except DiscordError as err:
        out(str(err))
        return 3


if __name__ == "__main__":
    sys.exit(main())
