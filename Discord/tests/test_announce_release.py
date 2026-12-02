import unittest

from announce_release import ANNOUNCEMENTS_CHANNEL_ID, announce, main, release_content


def release():
    return {"id": 1234, "tag_name": "v1.0.17", "draft": False, "prerelease": False,
            "html_url": "https://github.com/Argoss84/Abstergo-Chase/releases/tag/v1.0.17",
            "body": "- Communauté Discord\n- Deuxième nouveauté\n- Troisième\n- Quatrième"}


class ReleaseAPI:
    def __init__(self):
        self.calls = []
        self.messages = []
        self.fail_crosspost = False
        self.guild_id = "1000"

    def request(self, method, path, body=None):
        self.calls.append((method, path, body))
        if path == "/users/@me":
            return {"id": "bot"}
        if method == "GET" and path.endswith("?limit=100"):
            return self.messages
        if method == "GET":
            return {"guild_id": self.guild_id, "type": 5}
        if path.endswith("/crosspost"):
            if self.fail_crosspost:
                raise ValueError("Crosspost indisponible")
            self.messages[0]["flags"] = 1
            return self.messages[0]
        message = dict(body, id="42", author={"id": "bot"}, flags=0)
        self.messages.insert(0, message)
        return message


class TestRelease(unittest.TestCase):
    def test_trois_nouveautes_et_liens(self):
        content = release_content(release())
        self.assertEqual(content.count("• "), 3)
        self.assertNotIn("Quatrième", content)
        self.assertIn("Google Play : https://play.google.com/", content)
        self.assertIn("v1.0.17", content)

    def test_publication_et_relance_sans_doublon(self):
        api = ReleaseAPI()
        self.assertEqual(announce(api, "1000", release()), "42")
        announce(api, "1000", release())
        writes = [c for c in api.calls if c[0] == "POST"]
        self.assertEqual(len(writes), 2)
        self.assertEqual(writes[0][2]["allowed_mentions"], {"parse": []})
        self.assertTrue(writes[0][2]["enforce_nonce"])
        self.assertEqual(writes[1][1], f"/channels/{ANNOUNCEMENTS_CHANNEL_ID}/messages/42/crosspost")

    def test_relance_apres_echec_crosspost(self):
        api = ReleaseAPI()
        api.fail_crosspost = True
        with self.assertRaises(ValueError):
            announce(api, "1000", release())
        api.fail_crosspost = False
        announce(api, "1000", release())
        self.assertEqual(len(api.messages), 1)
        self.assertEqual(api.messages[0]["flags"], 1)

    def test_aucun_envoi_beta_ou_brouillon(self):
        for field in ("draft", "prerelease"):
            r = release()
            r[field] = True
            api = ReleaseAPI()
            self.assertIsNone(announce(api, "1000", r))
            self.assertEqual(api.calls, [])

    def test_mauvais_serveur_refuse_avant_envoi(self):
        api = ReleaseAPI()
        with self.assertRaises(ValueError):
            announce(api, "autre-serveur", release())
        self.assertEqual(len(api.calls), 1)

    def test_desactive_par_defaut(self):
        self.assertEqual(main(env={}, api_factory=lambda _: self.fail("appel réseau"),
                              out=lambda _: None), 0)

    def test_version_invalide_refusee_avant_reseau(self):
        r = release()
        r["tag_name"] = "autre-produit"
        api = ReleaseAPI()
        with self.assertRaises(ValueError):
            announce(api, "1000", r)
        self.assertEqual(api.calls, [])
