import os
import json
import unittest

from bvp_discord.config import PERMISSIONS, load_config
from bvp_discord.plan import build_plan, overwrite_bits, CommunityNotEnabled, _onboarding_view, _onboarding_payload
from tests.simulate import BOT_ID, GUILD_ID, empty_state, simulate

SERVEUR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "serveur.json")


def index(actions, kind, target=None):
    for i, a in enumerate(actions):
        if a.kind == kind and (target is None or a.target == target):
            return i
    raise AssertionError(f"action {kind} {target} absente")


class TestPlan(unittest.TestCase):
    def setUp(self):
        self.cfg = load_config(SERVEUR)
        self.vide = empty_state()

    def test_serveur_vide(self):
        actions = build_plan(self.cfg, self.vide)
        self.assertEqual(sum(a.kind == "create_role" for a in actions), 18)
        nb_salons = len(self.cfg["categories"]) + sum(len(c["channels"]) for c in self.cfg["categories"])
        self.assertEqual(sum(a.kind == "create_channel" for a in actions), nb_salons)
        communaute = index(actions, "community")
        self.assertLess(index(actions, "create_channel", "règles"), communaute)
        self.assertLess(index(actions, "create_channel", "modération"), communaute)
        self.assertGreater(index(actions, "create_channel", "annonces"), communaute)
        self.assertGreater(index(actions, "create_channel", "cherche-partie"), communaute)
        self.assertGreater(index(actions, "onboarding"), communaute)

    def test_idempotent(self):
        construit = simulate(self.vide, build_plan(self.cfg, self.vide))
        self.assertEqual(build_plan(self.cfg, construit), [])

    def test_communaute_absente(self):
        self.vide["guild"]["features"] = []
        with self.assertRaises(CommunityNotEnabled):
            build_plan(self.cfg, self.vide)

    def test_accueil_reponse_discord_reelle(self):
        path = os.path.join(os.path.dirname(__file__), "fixtures", "onboarding-2026-12-02.json")
        with open(path, encoding="utf-8") as f:
            fixture = json.load(f)
        ob = fixture["onboarding"]
        refs = fixture["channel_refs"]
        for prompt in ob["prompts"]:
            for option in prompt["options"]:
                refs.update({i: "@role:" + option["title"] for i in option["role_ids"]})
        self.assertEqual(_onboarding_view(ob, refs),
                         _onboarding_view(_onboarding_payload(self.cfg, ob), {}))

    def test_accueil_associations_sans_ordre(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        etat["onboarding"]["default_channel_ids"].reverse()
        self.assertEqual(build_plan(self.cfg, etat), [])

    def test_accueil_detecte_vrais_ecarts(self):
        for mutation in ("in_onboarding", "channel_ids", "option_order", "default_channels"):
            with self.subTest(mutation=mutation):
                etat = simulate(self.vide, build_plan(self.cfg, self.vide))
                ob = etat["onboarding"]
                prompt = ob["prompts"][0]
                if mutation == "in_onboarding":
                    prompt["in_onboarding"] = False
                elif mutation == "channel_ids":
                    prompt["options"][0]["channel_ids"] = ["123"]
                elif mutation == "option_order":
                    prompt["options"].reverse()
                else:
                    ob["default_channel_ids"].pop()
                self.assertEqual([a.kind for a in build_plan(self.cfg, etat)], ["onboarding"])

    def test_mise_a_jour_sujet(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        next(c for c in etat["channels"] if c["name"] == "discussions")["topic"] = "ancien"
        actions = build_plan(self.cfg, etat)
        self.assertEqual([(a.kind, a.target) for a in actions], [("update_channel", "discussions")])

    def test_overwrites(self):
        actions = build_plan(self.cfg, self.vide)
        testeurs = actions[index(actions, "create_channel", "testeurs")].payload
        ows = {o["id"]: o for o in testeurs["permission_overwrites"]}
        self.assertEqual(ows["@everyone"]["deny"], str(PERMISSIONS["VIEW_CHANNEL"]))
        self.assertEqual(ows["@role:Testeur"]["allow"], str(PERMISSIONS["VIEW_CHANNEL"]))
        self.assertEqual(ows["@bot"]["type"], 1)

    def test_overwrite_bits(self):
        self.assertEqual(overwrite_bits(["VIEW_CHANNEL", "SEND_MESSAGES"]), str(1024 + 2048))

    def test_message_regles_inchange(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        self.assertEqual(etat["bot_messages"]["règles"][0]["content"],
                         next(ch for c in self.cfg["categories"] for ch in c["channels"]
                              if ch["name"] == "règles")["texte"])
        etat["bot_messages"]["règles"][0]["content"] = "ancienne version"
        actions = build_plan(self.cfg, etat)
        self.assertEqual([a.kind for a in actions], ["message"])
        self.assertEqual(actions[0].payload["message_id"], etat["bot_messages"]["règles"][0]["id"])

    def test_ne_supprime_rien(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        etat["channels"].append({"id": "77", "name": "général", "type": 0, "parent_id": None})
        self.assertEqual(build_plan(self.cfg, etat), [])

    def test_mise_a_jour_forum_sans_type(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        next(c for c in etat["channels"] if c["name"] == "idées")["topic"] = "ancien"
        actions = build_plan(self.cfg, etat)
        self.assertNotIn("type", actions[0].payload)

    def test_annonces_converti_en_type_annonce(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        next(c for c in etat["channels"] if c["name"] == "annonces")["type"] = 0
        actions = build_plan(self.cfg, etat)
        self.assertEqual(actions[0].payload["type"], 5)

    def test_icone_introuvable_ignoree(self):
        self.cfg["icon"] = "/nulle/part/icone.png"
        self.assertNotIn("icon", [a.kind for a in build_plan(self.cfg, self.vide)])

    def test_etiquettes_gardent_leur_id(self):
        etat = simulate(self.vide, build_plan(self.cfg, self.vide))
        forum = next(c for c in etat["channels"] if c["name"] == "cherche-partie")
        aix_id = forum["available_tags"][0]["id"]
        forum["available_tags"] = forum["available_tags"][:3]
        actions = build_plan(self.cfg, etat)
        tags = actions[0].payload["available_tags"]
        self.assertEqual(len(tags), 15)
        self.assertEqual(tags[0]["id"], aix_id)


if __name__ == "__main__":
    unittest.main()
