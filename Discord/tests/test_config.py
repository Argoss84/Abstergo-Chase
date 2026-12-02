import copy
import os
import unittest

from bvp_discord.config import load_config, validate

ICI = os.path.dirname(os.path.abspath(__file__))
SERVEUR = os.path.join(ICI, "..", "serveur.json")

ZONES = [
    "Aix-en-Provence", "Auvergne-Rhône-Alpes", "Bourgogne-Franche-Comté", "Bretagne",
    "Centre-Val de Loire", "Corse", "Grand Est", "Hauts-de-France", "Île-de-France",
    "Normandie", "Nouvelle-Aquitaine", "Occitanie", "Pays de la Loire",
    "Provence-Alpes-Côte d'Azur", "Outre-mer",
]


def salon(cfg, nom):
    for cat in cfg["categories"]:
        for ch in cat["channels"]:
            if ch["name"] == nom:
                return ch
    raise KeyError(nom)


class TestConfig(unittest.TestCase):
    def setUp(self):
        self.cfg = load_config(SERVEUR)

    def test_fichier_reel_valide(self):
        self.assertEqual(validate(self.cfg), [])

    def test_quinze_zones_dans_l_ordre(self):
        tags = [t["name"] for t in salon(self.cfg, "cherche-partie")["tags"]]
        self.assertEqual(tags, ZONES)

    def test_aucun_role_de_camp(self):
        noms = {r["name"].lower() for r in self.cfg["roles"]}
        self.assertFalse(noms & {"agent", "agents", "rogue", "rogues"})

    def test_role_de_camp_refuse(self):
        cfg = copy.deepcopy(self.cfg)
        cfg["roles"].append({"name": "Rogue", "permissions": []})
        self.assertTrue(any("Rogue" in e for e in validate(cfg)))

    def test_trop_d_etiquettes(self):
        cfg = copy.deepcopy(self.cfg)
        salon(cfg, "cherche-partie")["tags"] = [{"name": f"t{i}"} for i in range(21)]
        self.assertTrue(any("20" in e for e in validate(cfg)))

    def test_role_inconnu_dans_overwrite(self):
        cfg = copy.deepcopy(self.cfg)
        salon(cfg, "testeurs")["overwrites"] = {"Fantôme": {"allow": ["VIEW_CHANNEL"]}}
        self.assertTrue(any("Fantôme" in e for e in validate(cfg)))

    def test_droit_hors_bot(self):
        cfg = copy.deepcopy(self.cfg)
        cfg["roles"][0]["permissions"] = ["ADMINISTRATOR"]
        self.assertTrue(any("ADMINISTRATOR" in e for e in validate(cfg)))

    def test_onboarding_minimum(self):
        cfg = copy.deepcopy(self.cfg)
        cfg["onboarding"]["default_channels"] = cfg["onboarding"]["default_channels"][:6]
        self.assertTrue(validate(cfg))

    def test_textes_trop_longs(self):
        cfg = copy.deepcopy(self.cfg)
        salon(cfg, "discussions")["topic"] = "x" * 1025
        self.assertTrue(any("1024" in e for e in validate(cfg)))

    def test_noms_uniques(self):
        cfg = copy.deepcopy(self.cfg)
        cfg["categories"][0]["channels"].append({"name": "discussions", "type": "text"})
        self.assertTrue(any("discussions" in e for e in validate(cfg)))

    def test_bot_peut_publier_dans_un_salon_ferme(self):
        cfg = copy.deepcopy(self.cfg)
        salon(cfg, "règles")["overwrites"].pop("@bot", None)
        self.assertTrue(any("règles" in e and "bot" in e for e in validate(cfg)))

    def test_textes_inclus(self):
        self.assertIn("Agents", salon(self.cfg, "règles")["texte"])


if __name__ == "__main__":
    unittest.main()
