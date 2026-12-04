"""Client minimal de l'API REST v10 de Discord (bibliothèque standard uniquement)."""

import json
import time
import urllib.error
import urllib.request

BASE = "https://discord.com/api/v10"
USER_AGENT = "DiscordBot (https://github.com/Argoss84/Abstergo-Chase, 1) BVP-setup"
MAX_RETRIES = 5


class DiscordError(Exception):
    def __init__(self, status, message):
        super().__init__(f"Discord a répondu {status} : {message}")
        self.status = status


class DiscordAPI:
    def __init__(self, token, opener=urllib.request.urlopen, sleep=time.sleep):
        self._token = token
        self._opener = opener
        self._sleep = sleep

    def request(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        for _ in range(MAX_RETRIES + 1):
            req = urllib.request.Request(BASE + path, data=data, method=method)
            req.add_header("Authorization", "Bot " + self._token)
            req.add_header("User-Agent", USER_AGENT)
            if data is not None:
                req.add_header("Content-Type", "application/json")
            try:
                with self._opener(req, timeout=30) as resp:
                    raw = resp.read()
                    return json.loads(raw) if raw else None
            except urllib.error.HTTPError as err:
                payload = _read_json(err)
                if err.code == 429:
                    self._sleep(payload.get("retry_after", 1))
                    continue
                raise DiscordError(err.code, _describe(payload)) from None
        raise DiscordError(429, "limitation de débit persistante")


def _read_json(err):
    try:
        return json.loads(err.read() or b"{}")
    except ValueError:
        return {}


def _describe(payload):
    msg = payload.get("message", "erreur inconnue")
    if payload.get("errors"):
        msg += " " + json.dumps(payload["errors"], ensure_ascii=False)[:500]
    return msg
