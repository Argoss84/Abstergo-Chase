"""Fausse API Discord en mémoire : enregistre les appels et simule les réponses utiles."""

import itertools

from tests.simulate import BOT_ID, GUILD_ID, empty_state


class FakeAPI:
    def __init__(self, state=None):
        self.state = state or empty_state()
        self.calls = []
        self._ids = itertools.count(7000)

    def request(self, method, path, body=None):
        self.calls.append((method, path, body))
        g = f"/guilds/{GUILD_ID}"
        if method == "GET":
            return {
                g: self.state["guild"],
                g + "/roles": self.state["roles"],
                g + "/channels": self.state["channels"],
                g + "/auto-moderation/rules": self.state["automod"],
                g + "/onboarding": self.state["onboarding"],
                "/users/@me": {"id": BOT_ID},
            }.get(path.split("?")[0], [])
        if method == "POST":
            return dict(body or {}, id=str(next(self._ids)))
        return dict(body or {})

    def writes(self):
        return [c for c in self.calls if c[0] != "GET"]
