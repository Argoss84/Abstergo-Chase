"""Annonce une version publique ; ignore les brouillons et préversions."""

import json
import os
import re
import sys

from bvp_discord.api import DiscordAPI, DiscordError

ANNOUNCEMENTS_CHANNEL_ID = "1577698443650924545"
PLAY_STORE = "https://play.google.com/store/apps/details?id=com.brokenveilprotocol.app"


def release_content(release):
    tag = release.get("tag_name", "")
    if not re.fullmatch(r"v?\d+\.\d+\.\d+(?:\+\d+)?", tag):
        raise ValueError("La version doit avoir la forme v1.0.17 ou 1.0.17+18.")
    url = release.get("html_url", "")
    if not re.fullmatch(r"https://github\.com/Argoss84/Abstergo-Chase/releases/tag/[^\s]+", url):
        raise ValueError("Le lien de version GitHub est invalide.")
    bullets = []
    for line in (release.get("body") or "").splitlines():
        match = re.match(r"^\s*[-*+]\s+(.+)", line)
        if match:
            bullets.append("• " + match.group(1).strip()[:250])
        if len(bullets) == 3:
            break
    lines = [f"Broken Veil Protocol {tag} est disponible.", *bullets,
             f"Google Play : {PLAY_STORE}", f"Notes de version : {url}"]
    return "\n".join(lines)


def announce(api, guild_id, release):
    if release.get("draft") or release.get("prerelease"):
        return None
    content = release_content(release)
    channel = f"/channels/{ANNOUNCEMENTS_CHANNEL_ID}"
    details = api.request("GET", channel)
    if details.get("guild_id") != guild_id or details.get("type") != 5:
        raise ValueError("Le salon cible doit être le salon d’annonces du serveur configuré.")
    bot_id = api.request("GET", "/users/@me")["id"]
    marker = f"Notes de version : {release['html_url']}"
    recent = api.request("GET", channel + "/messages?limit=100")
    message = next((m for m in recent if m.get("author", {}).get("id") == bot_id
                    and marker in m.get("content", "").splitlines()), None)
    if message is None:
        release_id = str(release.get("id", ""))
        if not release_id.isdecimal() or len(release_id) > 20:
            raise ValueError("Identifiant de version GitHub invalide.")
        message = api.request("POST", channel + "/messages", {
            "content": content, "allowed_mentions": {"parse": []},
            "nonce": release_id, "enforce_nonce": True,
        })
    if not message.get("flags", 0) & 1:
        api.request("POST", channel + f"/messages/{message['id']}/crosspost")
    return message["id"]


def main(env=None, api_factory=DiscordAPI, out=print):
    env = os.environ if env is None else env
    if env.get("DISCORD_RELEASE_ANNOUNCEMENTS") != "true":
        out("Annonces de versions désactivées en attendant la sortie publique Google Play.")
        return 0
    for name in ("DISCORD_BOT_TOKEN", "DISCORD_GUILD_ID", "GITHUB_EVENT_PATH"):
        if not env.get(name):
            out(f"{name} manquant.")
            return 2
    try:
        with open(env["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
        if event.get("action") != "published" or "release" not in event:
            out("Cet événement n’est pas une publication de version.")
            return 0
        message_id = announce(api_factory(env["DISCORD_BOT_TOKEN"]),
                              env["DISCORD_GUILD_ID"], event["release"])
        out("Annonce publiée : " + message_id if message_id else "Préversion ignorée.")
        return 0
    except (DiscordError, ValueError, OSError) as err:
        out(str(err))
        return 3


if __name__ == "__main__":
    sys.exit(main())
