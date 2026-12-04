import io
import json
import os
import tempfile
import unittest
import urllib.error

from bvp_discord.api import DiscordAPI, DiscordError
from bvp_discord.apply import apply_plan
from bvp_discord.plan import Action
from tests.fake_api import FakeAPI
from tests.simulate import GUILD_ID, empty_state

import setup

SERVEUR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "serveur.json")
CLE = "cle-secrete-123"


class FakeResponse(io.BytesIO):
    status = 200

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


def http_error(code, body):
    return urllib.error.HTTPError("https://discord.com/api/v10/x", code, "err", {},
                                  io.BytesIO(json.dumps(body).encode()))


class TestApi(unittest.TestCase):
    def test_429_reessaie(self):
        reponses = [http_error(429, {"retry_after": 0, "message": "limite"}),
                    FakeResponse(b'{"ok": true}')]
        pauses = []

        def opener(req, timeout=None):
            r = reponses.pop(0)
            if isinstance(r, Exception):
                raise r
            return r

        api = DiscordAPI(CLE, opener=opener, sleep=pauses.append)
        self.assertEqual(api.request("GET", "/users/@me"), {"ok": True})
        self.assertEqual(pauses, [0])

    def test_erreur_sans_cle(self):
        def opener(req, timeout=None):
            raise http_error(401, {"message": "401: Unauthorized", "code": 0})

        with self.assertRaises(DiscordError) as ctx:
            DiscordAPI(CLE, opener=opener).request("GET", "/users/@me")
        self.assertEqual(ctx.exception.status, 401)
        self.assertNotIn(CLE, str(ctx.exception))

    def test_entete_autorisation(self):
        vus = []

        def opener(req, timeout=None):
            vus.append(req)
            return FakeResponse(b"{}")

        DiscordAPI(CLE, opener=opener).request("POST", "/x", {"a": 1})
        self.assertEqual(vus[0].get_header("Authorization"), "Bot " + CLE)
        self.assertEqual(vus[0].full_url, "https://discord.com/api/v10/x")


class TestApply(unittest.TestCase):
    def test_action_en_echec_identifiee_et_arret(self):
        class Panne(FakeAPI):
            def request(self, method, path, body=None):
                if len(self.calls) == 1:
                    raise DiscordError(403, "Missing Permissions")
                return super().request(method, path, body)
        api, sorties = Panne(), []
        actions = [Action("create_role", name, {"name": name}) for name in ("A", "B", "C")]
        with self.assertRaises(DiscordError):
            apply_plan(api, GUILD_ID, actions, empty_state(), out=sorties.append)
        self.assertEqual(sorties, ["Application : create_role : A", "Application : create_role : B",
                                   "Action en échec : create_role : B"])
        self.assertEqual(len(api.calls), 1)

    def test_resolution_references(self):
        api = FakeAPI()
        actions = [
            Action("create_role", "Testeur", {"name": "Testeur", "permissions": "0"}),
            Action("create_channel", "testeurs", {"name": "testeurs", "type": 0, "permission_overwrites": [
                {"id": "@role:Testeur", "type": 0, "allow": "1024", "deny": "0"},
                {"id": "@everyone", "type": 0, "allow": "0", "deny": "1024"}]}),
        ]
        self.assertEqual(apply_plan(api, GUILD_ID, actions, empty_state()), 2)
        self.assertEqual(api.calls[0][:2], ("POST", f"/guilds/{GUILD_ID}/roles"))
        self.assertEqual(api.calls[1][:2], ("POST", f"/guilds/{GUILD_ID}/channels"))
        ows = [o["id"] for o in api.calls[1][2]["permission_overwrites"]]
        self.assertEqual(ows, ["7000", GUILD_ID])

    def test_onboarding_ids_generes(self):
        api = FakeAPI()
        actions = [Action("onboarding", "accueil", {"prompts": [{"title": "Où ?", "options": [
            {"title": "A", "role_ids": []}, {"title": "B", "role_ids": []}]}],
            "default_channel_ids": [], "enabled": True, "mode": 0})]
        apply_plan(api, GUILD_ID, actions, empty_state())
        corps = api.calls[0][2]
        ids = [corps["prompts"][0]["id"]] + [o["id"] for o in corps["prompts"][0]["options"]]
        self.assertEqual(len(set(ids)), 3)
        self.assertEqual(api.calls[0][0], "PUT")

    def test_icone_data_uri(self):
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as f:
            f.write(b"\x89PNG")
        api = FakeAPI()
        apply_plan(api, GUILD_ID, [Action("icon", "serveur", {"path": f.name})], empty_state())
        self.assertTrue(api.calls[0][2]["icon"].startswith("data:image/png;base64,"))


class TestMain(unittest.TestCase):
    def setUp(self):
        self.sorties = []
        self.env = {"DISCORD_BOT_TOKEN": CLE, "DISCORD_GUILD_ID": GUILD_ID}

    def lancer(self, argv, api, env=None):
        return setup.main(argv, api_factory=lambda cle: api,
                          env=self.env if env is None else env, out=self.sorties.append)

    def test_dry_run_aucun_appel_ecriture(self):
        api = FakeAPI()
        self.assertEqual(self.lancer(["--dry-run", "--config", SERVEUR], api), 0)
        self.assertEqual(api.writes(), [])
        self.assertTrue(any("changements prévus" in s for s in self.sorties))

    def test_variables_manquantes(self):
        self.assertEqual(self.lancer(["--config", SERVEUR], FakeAPI(), env={}), 2)
        self.assertTrue(any("DISCORD_BOT_TOKEN manquant" in s for s in self.sorties))

    def test_communaute_absente_arret_avant_automod(self):
        for argv in ([], ["--dry-run"]):
            with self.subTest(argv=argv):
                state = empty_state()
                state["guild"]["features"] = []
                api = FakeAPI(state)
                self.assertEqual(self.lancer(argv + ["--config", SERVEUR], api), 4)
                self.assertEqual(api.calls, [("GET", f"/guilds/{GUILD_ID}", None)])
                self.assertIn("Activez la Communauté à la main", self.sorties[-1])

    def test_description_invalide_avant_reseau(self):
        with open(SERVEUR, encoding="utf-8") as f:
            cfg = json.load(f)
        cfg["roles"].append({"name": "Agent", "permissions": []})
        dossier = os.path.dirname(os.path.abspath(SERVEUR))
        for cat in cfg["categories"]:
            for ch in cat["channels"]:
                if "texte" in ch:
                    ch["texte"] = os.path.join(dossier, ch["texte"])
        with tempfile.TemporaryDirectory() as tmp:
            chemin = os.path.join(tmp, "serveur.json")
            with open(chemin, "w", encoding="utf-8") as f:
                json.dump(cfg, f)
            api = FakeAPI()
            self.assertEqual(self.lancer(["--config", chemin], api), 1)
            self.assertEqual(api.calls, [])

    def test_application_annonce_les_changements(self):
        api = FakeAPI()
        self.assertEqual(self.lancer(["--config", SERVEUR], api), 0)
        self.assertTrue(any("appliqués" in s for s in self.sorties))

    def test_erreur_discord_code_3(self):
        class Panne(FakeAPI):
            def request(self, method, path, body=None):
                raise DiscordError(403, "Missing Permissions")
        self.assertEqual(self.lancer(["--config", SERVEUR], Panne()), 3)
        self.assertTrue(any("403" in s for s in self.sorties))


if __name__ == "__main__":
    unittest.main()
