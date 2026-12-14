#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Extract MobLog's instance and encounter index from the pinned ATT sources."""
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.request import urlopen

import import_att as att

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from trinity import import_catalog as trinity

FOREVER_INSTANCES = {
    230: ("Dire Maul", 2557, 429),
    2959: ("City of Dalaran", 16544, 2959),
    2970: ("The Drowned City", 16550, 2970),
    2981: ("Hyjal Summit", 16597, 2981),
    2999: ("Ruins of Lordaeron", 16611, 2999),
    78790: ("The Barrow Deeps", 16871, 3052),
    760: ("Onyxia's Lair", 2159, 249),
}
FOREVER_MINIMAP_DUNGEONS = {
    2974: ("blackmawhold", {
        1029741: False,
        1029742: "Festering Grotto",
        1029743: "Depths of the Fallen Grove",
        1029744: "Depths of the Elders",
        1029745: "Depths of the Burrow",
        1029746: "Depths of Forbidden Magic",
    }),
    2994: ("alcazprison", {1029941: False, 1029942: "Maximum Security"}),
    2998: ("excavationsite", {1029981: False}),
    2999: ("ruinsoflordaeron", {1029991: False}),
    3001: ("shapersterrace", {1030011: False}),
    3039: ("kroldok", {1030391: False}),
    3065: ("hallofthanes", {1030651: False}),
}
FOREVER_MINIMAP_NPCS = {
    2974: {"Moontouched Wanderer": -269104, "Gortek the Apprentice": -269111},
    3039: {"Bossman Toof": -264773},
}
HYJAL = {
    3337: ("Bandalar", (249790,)),
    3338: ("Old Gloomlurker", (250070,)),
    3339: ("Time-Lost Battalion", (250080, 250081, 263564)),
    3340: ("Sylvestris Dusksong", (257638,)),
    3341: ("Anara Chillwind", (249787,)),
    3342: ("Elder Minderel", (253861,)),
    3343: ("Tracker Stillwind", (250074,)),
    3344: ("Ancient of Decay", (250076,)),
    3345: ("Gharalis the Abyssal", (250075,)),
    3346: ("Kathris the Haunted", (250077,)),
    3347: ("Council of Thorns", (250082,)),
    3348: ("Nythus the Dreambound", (250078,)),
    3349: ("The Wild King", (250079,)),
}
RAID_COMMIT = "ee4b98f87dca3004f2586477678fb4fdff57b57d"
RAID_SHA256 = "01d4e63f87aa4a2f866454418a5036ce78ebf125ced09b168d2bc1c68e901c80"
RAID_SOURCE = Path("tools/forever/source/hyjal-raid-instances.lua")
RAID_URL = f"https://raw.githubusercontent.com/ATTWoWAddon/AllTheThings/{RAID_COMMIT}/db/Camelot/Categories/Instances.lua"
MAP_REPO = "https://raw.githubusercontent.com/rickbme/noobs-forever-dungeon-mapper/1a9554b88c7fd7d476b9fbdaace5b710b17917d7"
MAP_SOURCES = {
    "native-DungeonBosses.lua": ("NoobsForeverDungeonMapper/Data/DungeonBosses.lua",
                                "4706cd1173b9eb56f58aa2cd0fa02cf13a5235b9fef26349a894f7e9a436cd5c"),
    "native-Dungeons.lua": ("NoobsForeverDungeonMapper/Data/Dungeons.lua",
                            "c5c4cfd6f1283ce21b6d1384dd986e68e3a7a7a1bc7ccfa58a8914192556d54b"),
    "native-map-license": ("LICENSE", "896c76f3ecb7f2ed1d30cf42f67e19f93f46aba9263d9675f31742dc65dec296"),
}
MINIMAP_REPO = "https://raw.githubusercontent.com/Checkov23/ForeverDungeonRoutes/8ce7b6b175f4cb69e333b12ef604b7faa284291b"
MINIMAP_SOURCES = {
    "fdr-minimap-license": ("LICENSE", "546a298a1c5ece20ea68dea22e1e64af0d8e617e2b36628481668d70e5bd36c8"),
    "fdr-Minimaps.lua": ("ForeverDungeonRoutes/Data/Minimaps.lua",
                        "ad808b6235183616425f47ebfc95fa1ecaade6129e0c0ee5ce0422e65bbb0ea4"),
    "fdr-DefaultRoutes.lua": ("ForeverDungeonRoutes/Data/DefaultRoutes.lua",
                             "1a8b0706caaaa3486e7be4912e092199c4b42246e454d6a28f87dd36d0667930"),
    "fdr-Pictures.lua": ("ForeverDungeonRoutes/Data/Pictures.lua",
                         "1bd5bfe14aa4a01747eb8cfd8242c9ec98af789631dc4bc86cd39efe34a24dcc"),
}
RAID_MAP_REPO = "https://raw.githubusercontent.com/Checkov23/ForeverDungeonRoutes/10e1ba4c2b507617440a3b0a7f52ecd519f7766a"
RAID_MAP_SOURCES = {
    "fdr-raid-LICENSE": ("LICENSE", "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986"),
    "fdr-raid-Minimaps.lua": ("ForeverDungeonRoutes/Data/Minimaps.lua",
                              "fbbe0e8ec82f749fe693b65b340437285f71c1aba47504278a9e15db5797595e"),
    "fdr-raid-DefaultRoutes.lua": ("ForeverDungeonRoutes/Data/DefaultRoutes.lua",
                                   "c94c84818a6b43c3462846697c9f86b5c518185e078d5ab16ba84985809fc392"),
    "fdr-raid-Pictures.lua": ("ForeverDungeonRoutes/Data/Pictures.lua",
                              "9bca43b679afd367b742b2c4e3865598fa2918f6b1c9ff008681351f6d6553d9"),
}
MAPUTILS_REPO = "https://raw.githubusercontent.com/d4kir92/MapUtils/17287ba542bd7bd731b27673a1b52ef671ebf71a"
MAPUTILS_SOURCES = {
    "maputils-hyjal-LICENSE": ("LICENSE", "16af9170320bb7490aa79397b543537e3015a620491a95c339bb4ebd70cbefb4"),
    "maputils-hyjal-instances.lua": ("data/forever/instances.lua",
                                     "6f77ed4ff5445d16265e642f923e30ee72e95ac2c5ec8824e1b22a64ed957881"),
    "maputils-hyjal-position.lua": ("shared/InstanceMap/instance_pos_data.lua",
                                    "07ed16e1e21265375f6d9674ee8fe75e8f1b030c9765c831b153c6836012f68d"),
}
STAIR_REPO = "https://raw.githubusercontent.com/Babilounet/SimpleDungeonMap/b41181588b98391e160a0bd25531de45e5360381"
STAIR_SOURCES = {
    "sdm-DungeonData.lua": ("DungeonData.lua", "fc2f99e7f2d9e8d012e7f3d4e55837992714ecbe4a8b1df395d3da7d64d754a6"),
    "sdm-license": ("LICENSE", "0d6cc1fbc178f0bf30b1792267fd34c1773e1afb98eb87e3883822ee3740ecd5"),
}
CLASSIC_REPO = "https://raw.githubusercontent.com/azerothcore/azerothcore-wotlk/a1a521bed7ef6fc04dcf77d64099a926b6a3850e/data/sql/base/db_world"
CLASSIC_SOURCES = {
    "quest_template": "5dc7e6c92ea6875a5fc68cf5d3e33150e86cda5819a11af0c59217b24c63a37f",
    "quest_template_addon": "ca1081203af9dc5ab9b948d94652a66674d116ce387f629595ec38f89c4af5d2",
    "creature_queststarter": "9c9598115adbc69d8c2d152e0fdb92fbbc727a42417837443d1cee5f3eee0a0a",
    "creature_questender": "926b56956cba585f14b9fb2fa9ea5ba52096fc18182b9a3dab02fc9a0462bb72",
    "gameobject_queststarter": "5d497aeacadf10c0fa077590a0020ac9048e259445355e74954cb77d7b38d39b",
    "gameobject_questender": "4e0c371a8f47ee53bac822753389c54d734d9e0aeb0e73b73b1eb124745e7e4b",
    "item_template": "bd4859be01946ca1521f7896f558f665e1e1d98890757a3df30e717b62768cc6",
}
ENDPOINTS = {
    "creature_queststarter": ("starts", "n"),
    "gameobject_queststarter": ("starts", "o"),
    "creature_questender": ("ends", "n"),
    "gameobject_questender": ("ends", "o"),
}
# Onyxia quest routes checked against https://foreverquestlog.com/quests/<id>/.
FOREVER_NPC_POINTS = {
    4949: (1454, 31.7, 37.8), 14392: (1454, 51.7, 75.5),
    1748: (1453, 80.2, 38.4), 14394: (1453, 67.2, 85.5),
    3188: (1411, 55.9, 74.7),
}
FOREVER_QUESTS = {
    7490: (4949, "Collect Onyxia's head and deliver it to Thrall in Orgrimmar."),
    7491: (14392, "Meet Overlord Runthak near the gates of Orgrimmar for the victory ceremony."),
    7493: (14392, "Speak with Overlord Runthak as a master leatherworker. Requires Leatherworking 300."),
    7495: (1748, "Collect Onyxia's head and deliver it to Highlord Bolvar Fordragon in Stormwind."),
    7496: (14394, "Meet Major Mattingly at the gates of Stormwind for the victory ceremony."),
    7497: (14394, "Speak with Major Mattingly as a master leatherworker. Requires Leatherworking 300."),
    7507: (14368, "Bring the compendium to Lorekeeper Lydros in the library of Dire Maul."),
    7508: (14368, "Present the ancient blade to Lorekeeper Lydros in Dire Maul."),
    7509: (14368, "Heat the blade in Onyxia's breath, retrieve it and temper it in her remains. Return to Lorekeeper Lydros in Dire Maul."),
}
FOREVER_DROWNED_CITY_STOPS = {
    # Verified Forever turn-ins and short objective summaries for the Grom'gol chain.
    629: (2519, "Retrieve a shard from the Gri'lek tablet in the Vile Reef."),
    95748: (2519, "Make a rubbing of the Fall of Gurubashi tablet north of the Vile Reef."),
    95770: (2519, "Find the entrance to the Drowned City west of the Vile Reef."),
    95775: (2519, "Make rubbings of the four Tablets of I'lalai inside the Drowned City."),
    96078: (3188, "Bring the rubbings to Master Gadrin in Sen'jin Village."),
}


def quest_record():
    return {
        "level": 0, "factions": set(), "starts": set(), "ends": set(),
        "requires": set(), "maps": set(), "objectives": set(), "points": set(),
    }


def extract(flavor, cache, version):
    source = f"db/{flavor}/Categories/Instances.lua"
    raw = (cache / source).read_bytes()
    tree = json.loads((cache / "tree.json").read_bytes())
    blob = hashlib.sha1(f"blob {len(raw)}\0".encode() + raw).hexdigest()
    if tree["sha"] != att.COMMIT or tree.get("truncated") or not any(
        row["path"] == source and row["sha"] == blob for row in tree["tree"]
    ):
        raise ValueError(f"{source} differs from the pinned ATT snapshot")
    return parse_instances(raw, version)


def parse_instances(raw, version, include_drops=False, zones=False, unimplemented=None):
    text = raw.decode("utf-8-sig")
    aliases = {}
    for match in re.finditer(r"local ([A-Za-z_,]+)=([^;\n]+)", text):
        names, values = match[1].split(","), match[2].split(",")
        if len(names) == len(values):
            aliases.update(zip(names, values))
    marker = re.search(r"categories\.Zones\s*=\s*" if zones else r"categories\.Instances\s*=\s*", text)
    if not marker:
        raise ValueError("No instance data in ATT Instances.lua")
    instances = {}
    quests = {}

    def targets(fields):
        refs = set()
        providers = fields.get("providers")
        for provider in providers.values if isinstance(providers, att.Table) else ():
            if isinstance(provider, att.Table) and len(provider.values) >= 2:
                kind, ident = provider.values[:2]
                if kind in ("n", "i", "o") and att.integer(ident):
                    refs.add((kind, ident))
        return refs

    def coordinate_points(coords):
        if not isinstance(coords, att.Table):
            return
        for map_id, rows in coords.fields.items():
            if not att.integer(map_id) or not isinstance(rows, att.Table):
                continue
            for row in rows.values:
                if isinstance(row, att.Table) and len(row.values) >= 2:
                    x, y = row.values[:2]
                    if all(type(value) in (float, int) and 0 < value < 100 for value in (x, y)):
                        yield map_id, x, y

    def record_quest(ident, fields, children):
        quest = quests.setdefault(ident, quest_record())
        quest["level"] = max(quest["level"], att.integer(fields.get("lvl")) or 0)
        if fields.get("r") in (1, 2):
            quest["factions"].add(fields["r"])
        quest["starts"].update(("n", npc) for npc in att.numbers(fields.get("qgs")))
        quest["starts"].update(("i", item) for item in att.numbers(fields.get("qss")))
        quest["starts"].update(targets(fields))
        quest["requires"].update(att.numbers(fields.get("sourceQuests")))
        coords = fields.get("coords")
        if isinstance(coords, att.Table):
            quest["maps"].update(filter(att.integer, coords.fields))
            quest["points"].update(coordinate_points(coords))
        for child in children.values if isinstance(children, att.Table) else ():
            if not isinstance(child, att.Call):
                continue
            if aliases.get(child.name, child.name).removeprefix("_.Create") != "QuestObjective":
                continue
            data = next((arg.fields for arg in reversed(child.args) if isinstance(arg, att.Table)), {})
            if "u" in data or "rwp" in data or not isinstance(data.get("awp", 0), int) or data.get("awp", 0) > version:
                continue
            refs = targets(data) or {("n", npc) for npc in att.numbers(data.get("crs"))}
            quest["objectives"].update(refs)

    def drops(children):
        items = set()
        for node in children.values if isinstance(children, att.Table) else ():
            if not isinstance(node, att.Call):
                continue
            kind = aliases.get(node.name, node.name).removeprefix("_.Create")
            fields = next((arg.fields for arg in reversed(node.args) if isinstance(arg, att.Table)), {})
            if {"rwp", "u", "cost", "providers", "sourceQuests"} & fields.keys():
                continue
            index = 1 if kind == "ItemSource" else 0
            if kind in ("Item", "ItemSource", "Toy") and len(node.args) > index and att.integer(node.args[index]):
                items.add(node.args[index])
        return items

    def visit(node, instance=None, npc_entries=True):
        if isinstance(node, att.Table):
            for child in node.values:
                visit(child, instance, npc_entries)
            return
        if not isinstance(node, att.Call):
            return
        kind = aliases.get(node.name, node.name).removeprefix("_.Create")
        info = next((arg for arg in reversed(node.args) if isinstance(arg, att.Table)), att.Table({}, []))
        fields = info.fields
        patch = fields.get("awp", 0)
        first = node.args[0] if node.args else None
        if unimplemented is not None and kind == "Quest" and fields.get("u") == 1 and att.integer(first):
            unimplemented.add(first)
        if "u" in fields or "rwp" in fields or type(patch) is not int or patch > version:
            return
        children = fields.get("g") or (info if info.values else None)
        if kind == "Instance" and att.integer(first):
            coordinates = fields.get("coords")
            maps = list(filter(att.integer, coordinates.fields)) if isinstance(coordinates, att.Table) else []
            instance = instances.setdefault(first, {
                "raid": fields.get("isRaid") == 1,
                "map": att.integer(fields.get("mapID")) or 0,
                "icon": att.integer(fields.get("icon")) or 0,
                "entrance_map": maps[0] if len(maps) == 1 else 0,
                "entrance_points": set(),
                "server": att.integer(fields.get("savedInstanceID")) or 0,
                "area": att.integer(fields.get("zoneTextAreaID")) or 0,
                "level": att.integer(fields.get("lvl")) or 0,
                "encounters": {},
                "legacy_npcs": set(),
                "quests": set(),
                "drops": {},
            })
            instance["entrance_points"].update(coordinate_points(coordinates))
        elif kind == "Encounter" and instance is not None and att.integer(first):
            owners = att.numbers(fields.get("crs")) or att.numbers(fields.get("npcID"))
            instance["encounters"].setdefault(first, set()).update(owners)
            if include_drops:
                instance["drops"].setdefault(first, set()).update(drops(children))
            return
        elif kind == "NPC" and instance is not None and npc_entries and att.integer(first):
            instance["legacy_npcs"].add(first)
            if include_drops:
                instance["drops"].setdefault(-first, set()).update(drops(children))
            return
        elif kind == "AchievementCriteria" and instance is not None and fields.get("achID") in (62034, 62035):
            order = att.integer(fields.get("id"))
            providers = fields.get("providers")
            if order and isinstance(providers, att.Table):
                for provider in providers.values:
                    if isinstance(provider, att.Table) and len(provider.values) == 2:
                        tag, npc = provider.values
                        if tag == "n" and att.integer(npc):
                            instance["encounters"].setdefault(-order, set()).add(npc)
            return
        elif kind in ("Quest", "CharacterUnlockQuest") and (instance is not None or zones) and att.integer(first):
            if instance is not None and kind == "Quest":
                instance["quests"].add(first)
            record_quest(first, fields, children)
            if kind == "CharacterUnlockQuest" and att.integer(fields.get("itemID")):
                quests[first]["unlock_item"] = fields["itemID"]
                costs = fields.get("cost")
                for cost in costs.values if isinstance(costs, att.Table) else ():
                    if isinstance(cost, att.Table) and len(cost.values) == 3:
                        tag, item, count = cost.values
                        if tag == "i" and att.integer(item) and att.integer(count):
                            quests[first]["objectives"].add((tag, item, count))
            if zones and isinstance(children, att.Table):
                visit(children, instance, npc_entries)
            return
        elif kind not in ("Category", "Header", "CustomHeader", "Expansion", "Difficulty", "Map",
                          "Instance", "Achievement"):
            return
        if kind in ("Header", "CustomHeader") and instance is not None:
            npc_entries = first in (-16, -21, -27, -31, -46, -61)
            if include_drops and instance["area"] == 796 and first in (-361, -362, -363, -364):
                npc_entries = True  # Scarlet Monastery wings
            if include_drops and instance["area"] == 2057 and first == -19:
                for npc in att.numbers(fields.get("crs")):
                    instance["legacy_npcs"].add(npc)
                    instance["drops"].setdefault(-npc, set()).update(drops(children))
        if isinstance(children, att.Table):
            visit(children, instance, npc_entries)

    visit(att.Parser(text[marker.end():]).expr())
    return instances, quests


def forever_instances(baseline):
    path = ROOT / RAID_SOURCE
    if path.is_file():
        raw = path.read_bytes()
    else:
        with urlopen(RAID_URL, timeout=40) as response:
            raw = response.read()
    if hashlib.sha256(raw).hexdigest() != RAID_SHA256:
        raise ValueError("Forever raid supplement differs from the pinned ATT snapshot")
    if not path.is_file():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
    latest, quests = parse_instances(raw, 16001, include_drops=True)
    hyjal = latest[2981]
    hyjal["encounters"] = {key: set(members) for key, (_, members) in HYJAL.items()}
    barrow = latest[78790]
    barrow["encounters"] = baseline[78790]["encounters"]
    return latest, quests


def pinned_inputs():
    return [
        {"path": "tools/forever/source/native-openmap-license",
         "url": "https://raw.githubusercontent.com/openmap-world/openmap/c57b2f83c0ed986cc2c2aefb5cff3a64d1e4faee/LICENSE",
         "sha256": "c15ae8c57041934fa5bccc6b5ee7fb5059aba6e25470d79e90b2037720181b30"},
        {"path": "tools/forever/source/dungeon-quest-zones.lua",
         "url": f"https://raw.githubusercontent.com/ATTWoWAddon/AllTheThings/{RAID_COMMIT}/db/Camelot/Categories/Zones.lua",
         "sha256": "2f0b77f441f6b0e8575d060976f10b67db59a46e180fb5baa18d434b55d2f120"},
    ] + [
        {"path": "tools/forever/source/" + name, "url": f"{MAP_REPO}/{upstream}", "sha256": checksum}
        for name, (upstream, checksum) in MAP_SOURCES.items()
    ] + [
        {"path": "tools/forever/source/" + name, "url": f"{MINIMAP_REPO}/{upstream}", "sha256": checksum}
        for name, (upstream, checksum) in MINIMAP_SOURCES.items()
    ] + [
        {"path": "tools/forever/source/" + name, "url": f"{RAID_MAP_REPO}/{upstream}", "sha256": checksum}
        for name, (upstream, checksum) in RAID_MAP_SOURCES.items()
    ] + [
        {"path": "tools/forever/source/" + name, "url": f"{MAPUTILS_REPO}/{upstream}", "sha256": checksum}
        for name, (upstream, checksum) in MAPUTILS_SOURCES.items()
    ] + [
        {"path": "tools/forever/source/" + name, "url": f"{STAIR_REPO}/{upstream}", "sha256": checksum}
        for name, (upstream, checksum) in STAIR_SOURCES.items()
    ] + [
        {"path": f"tools/forever/source/legacy-{table}.sql", "url": f"{CLASSIC_REPO}/{table}.sql", "sha256": checksum}
        for table, checksum in CLASSIC_SOURCES.items()
    ]


def fetch_input(entry):
    path = ROOT / entry["path"]
    if path.is_file():
        with path.open("rb") as stream:
            checksum = hashlib.file_digest(stream, "sha256").hexdigest()
        if checksum != entry["sha256"]:
            raise ValueError(f"Unexpected checksum for {path.name}")
    else:
        with urlopen(entry["url"], timeout=60) as response:
            raw = response.read()
        if hashlib.sha256(raw).hexdigest() != entry["sha256"]:
            raise ValueError(f"Unexpected checksum for {path.name}")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
    return path


def forever_map_floors(inputs):
    license_path = ROOT / "MobLog/LICENSE-DungeonMaps"
    license_path.write_bytes(b"\n".join(inputs[name].read_bytes() for name in (
        "native-map-license", "native-openmap-license", "fdr-minimap-license", "sdm-license",
        "fdr-raid-LICENSE", "maputils-hyjal-LICENSE",
    )))
    by_floor, by_instance = {}, {}
    source = inputs["native-Dungeons.lua"].read_text(encoding="utf-8-sig")
    for match in re.finditer(r"^  \[(\d+)\] = \{.*?floors = \{(.*?)^    \},", source, re.M | re.S):
        server = int(match[1])
        floors = []
        for floor in re.finditer(r'uiMapID = (\d+), name = "([^"]+)", tiles = \{([\d,]+)\}', match[2]):
            map_id, name = int(floor[1]), floor[2]
            tiles = list(map(int, floor[3].split(",")))
            if len(tiles) != 12 or not all(tiles) or map_id in by_floor:
                raise ValueError(f"Unexpected map floor: {map_id}")
            floors.append((map_id, name, tiles))
            by_floor[map_id] = server
        if floors:
            by_instance[server] = floors
    if not by_instance.get(249):
        raise ValueError("Onyxia's map is missing from the pinned floor data")
    return by_floor, by_instance


def minimap_instance(route, tiles_by_floor, names, rare_encounters, path_floors=()):
    floors = {floor: index for index, floor in enumerate(names, 1)}
    passages = [[] for _ in floors]
    positions = {}
    for stop in route["stops"].values:
        entry = stop.fields
        rare = rare_encounters.get(entry["name"])
        ids = att.numbers(entry.get("encounters")) or ([rare] if rare else [])
        for ident in ids:
            positions[ident] = (floors[entry["floor"]], entry["x"], entry["y"])
    for link in route["links"].values:
        entry = link.fields
        passages[floors[entry["floor"]] - 1].append((floors[entry["to"]], entry["x"], entry["y"]))
    main = next(path.fields for path in route["paths"].values if path.fields["kind"] == "main")
    x, y = main["pts"].values[:2]
    passages[floors[main["floor"]] - 1].append((0, x, y))

    maps = []
    for floor, index in floors.items():
        tile_rows = tiles_by_floor.get(floor)
        tiles = [tile.values for tile in tile_rows.values] if tile_rows else []
        if any(len(tile) != 14 or not att.integer(tile[0]) or
                            not all(type(value) in (float, int) for value in tile) or
                            not (0 <= tile[1] < 1002 and 0 <= tile[2] < 668 and
                                 0 < tile[3] <= 1002 - tile[1] + .02 and 0 < tile[4] <= 668 - tile[2] + .02)
                            for tile in tiles):
            raise ValueError(f"Unexpected minimap tiles for floor {floor}")
        entry = (names[floor], tiles, passages[index - 1])
        if not tiles or floor in path_floors:
            paths = [path.fields["pts"].values for path in route["paths"].values if path.fields["floor"] == floor]
            if not paths or any(len(points) < 4 or len(points) % 2 or
                                not all(0 <= point <= 1 for point in points) for points in paths):
                raise ValueError(f"Missing route diagram for map floor {floor}")
            entry += (paths,)
        maps.append(entry)
    return maps, positions


def scholomance_minimap(route, tiles_by_floor):
    names = {
        306: "The Reliquary", 307: "Chamber of Summoning",
        308: "The Upper Study", 309: "Headmaster's Study",
    }
    maps, encounter_pins = minimap_instance(route, tiles_by_floor, names, {})
    # The main route crosses the Reliquary exit before the marked staircases.
    main_paths = {path.fields["floor"]: path.fields["pts"].values for path in route["paths"].values
                  if path.fields["kind"] == "main"}
    maps[0][2].append((2, *main_paths[306][-2:]))
    maps[1][2].append((1, *main_paths[307][:2]))
    # The Forever catalog stores Scholomance's loot under NPC IDs.
    encounter_npcs = {
        2801: 1853, 2802: 11261, 2803: 10505, 2804: 10503, 2805: 10506, 2806: 10502,
        2807: 10504, 2808: 10901, 2809: 10433, 2810: 10508, 2811: 11622, 2812: 10507,
        2813: 10432, 3055: 16118,
    }
    # These four minimaps use their native UI map rectangles, unlike the new
    # Forever dungeons whose floor IDs exist only in the source data.
    maps = [(name, tiles, passages, [], map_id) for (name, tiles, passages), map_id in zip(maps, names)]
    return maps, {-npc: encounter_pins[ident] for ident, npc in encounter_npcs.items()}


def source_table(source, prefix):
    return att.Parser(source.split(prefix, 1)[1]).expr()


def dalaran_minimap(route, tiles_by_floor, picture_source):
    underbelly = 1029592
    maps, positions = minimap_instance(route, tiles_by_floor, {underbelly: "The Underbelly", 1029591: False}, {})
    rooms = source_table(picture_source, "DR.Rooms.dalaran = ")
    boxes = []
    for room in rooms.values:
        for box in room.fields["boxes"].values:
            floor, *rectangle = box.values
            if floor == underbelly:
                boxes.append(rectangle)
    if not boxes:
        raise ValueError("Missing Dalaran Underbelly room geometry")
    maps[0] = (*maps[0], False, boxes)
    return maps, positions


def barrow_deeps_minimap(route, tiles_by_floor):
    maps, pins = minimap_instance(route, tiles_by_floor, {1030521: False}, {})
    # The catalog keys these achievement encounters separately from Blizzard's
    # DungeonEncounter records. Join the coordinates through the creature IDs.
    by_npc = {
        3483: 259866, 3484: 259907, 3485: 259905, 3486: 259904,
        3487: 259911, 3489: 259902, 3490: 259912, 3491: 259867,
    }
    return maps, {-npc: pins[ident] for ident, npc in by_npc.items()}


def hyjal_minimap(route, picture_source, tile_source, position_source):
    names = {1029811: False, 1029812: "The Undergrove", 1029813: "Emerald Antechamber",
             1029814: "Dreambound Pinnacle"}
    atlas = source_table(tile_source, "data.art[2981] = ").values[1].values
    art = {str(floor.values[0]): floor.values[3].fields for floor in atlas}
    tiles_by_floor, frames = {}, {}
    for floor, key in zip(names, ("2981", "2981_3", "2981_4", "2981_2")):
        layout = art[key]
        width, height = layout["w"], layout["h"]
        scale = min(1002 / width, 668 / height)
        left, top = (1002 - width * scale) / 2, (668 - height * scale) / 2
        uv = (1, 1, 1, 0, 0, 1, 0, 0) if layout["kind"] == "adt180" else (0, 0, 0, 1, 1, 0, 1, 1)
        tiles = []
        for tile in layout["tiles"].split(","):
            ident, x, y, w, h, layer = map(int, tile.split(":"))
            tiles.append(att.Table({}, [ident, round(left + x * scale, 4), round(top + y * scale, 4),
                                         round(w * scale, 4), round(h * scale, 4), *uv, layer]))
        tiles_by_floor[floor] = att.Table({}, tiles)
        world = source_table(picture_source, f"DR.Floors[{floor}] = ").fields["world"].values
        bounds = source_table(position_source, f'["{key}"] = ').values
        frames[floor] = (world, bounds, left, top, width * scale, height * scale)

    def project(floor, u, v):
        world, bounds, left, top, width, height = frames[floor]
        south, east, north, west = world
        x, y = north - v * (north - south), west - u * (west - east)
        _, south, north, east, west, *affine = bounds
        if affine:
            a, b, c, d, e, f = affine[0].values
            u, v = a * x + b * y + c, d * x + e * y + f
        else:
            u, v = (west - y) / (west - east), (north - x) / (north - south)
        if not (0 <= u <= 1 and 0 <= v <= 1):
            raise ValueError(f"Hyjal marker outside map artwork: floor {floor}, {u}, {v}")
        return round((left + u * width) / 1002, 5), round((top + v * height) / 668, 5)

    maps, pins = minimap_instance(route, tiles_by_floor, names, {})
    for floor, (_, _, passages) in zip(names, maps):
        passages[:] = [(target, *project(floor, u, v)) for target, u, v in passages]
    floors = list(names)
    pins = {ident: (index, *project(floors[index - 1], u, v)) for ident, (index, u, v) in pins.items()}
    return maps, pins


def map_passages(routes, stairs, by_instance):
    passages = {}
    for route in routes.values():
        for link in route.get("links", att.Table({}, [])).values:
            source, target, x, y = (link.fields.get(key) for key in ("floor", "to", "x", "y"))
            if source and target and 0 < source < 1000000 and 0 < target < 1000000 and 0 < x < 1 and 0 < y < 1:
                passages.setdefault(source, set()).add((target, x, y))
    # These numbered texture pages match the legacy map IDs used in MobLog.
    for server in (33, 36, 48, 70, 90, 329, 349):
        map_ids = [floor[0] for floor in by_instance[server]]
        for source, links in stairs[server].fields.items():
            for target, point in links.fields.items():
                if 1 <= source <= len(map_ids) and 1 <= target <= len(map_ids):
                    source_id, target_id = map_ids[source - 1], map_ids[target - 1]
                    pins = passages.setdefault(source_id, set())
                    x, y = point.values
                    if not any(pin[0] == target_id for pin in pins):
                        pins.add((target_id, x / 100, y / 100))
    return passages


# Additional floor and position facts from the Forever Guide Hub dungeon guides.
# Keyed by NPC so a translated or alternate encounter name cannot change the pin.
GUIDE_PINS = {
    34: {1696: (1, .499, .242), 1666: (1, .692, .309), 1717: (1, .782, .457),
         1663: (1, .146, .214), 1716: (1, .857, .510)},
    189: {3983: (1, .725, .601), 4543: (1, .247, .567), 3974: (2, .302, .846),
          6487: (2, .836, .741), 3975: (3, .785, .119), 4542: (4, .555, .251),
          3976: (4, .490, .285), 3977: (4, .491, .166)},
    33: {3914: (1, .670, .715), 3886: (1, .328, .448), 3927: (6, .591, .533),
         4275: (6, .625, .192), 4279: (7, .584, .828), 3872: (7, .631, .525)},
    48: {4887: (1, .329, .602), 12902: (2, .388, .200)},
    36: {3586: (1, .524, .502), 642: (1, .476, .866)},
    129: {7354: (1, .529, .672)},
    349: {12237: (1, .247, .874)},
    329: {10393: (1, .575, .652), 10997: (1, .043, .511), 10811: (1, .273, .750),
          10809: (2, .650, .490), 10440: (2, .372, .199)},
    209: {7275: (1, .297, .174), 7604: (1, .310, .160), 10082: (1, .549, .401),
          10080: (1, .524, .429), 7797: (1, .423, .330)},
    109: {5711: (1, .790, .396)},
}


def boss_positions(inputs, floors):
    source = inputs["native-Dungeons.lua"].read_text(encoding="utf-8-sig")
    extra = inputs["native-DungeonBosses.lua"].read_text(encoding="utf-8-sig")
    points = {}
    for server, layout in floors.items():
        pins = {}
        block = re.search(rf"^  \[{server}\] = \{{(.*?)^  \}},", source, re.M | re.S)[1]
        for name, floor, x, y in re.findall(r'name = "([^"]+)", floor = (\d+), x = ([\d.]+), y = ([\d.]+)', block):
            pins[name] = (int(floor), float(x), float(y))
        # OpenMap uses a different floor order for these two instances.
        group = re.search(rf"^\t\[{server}\] = \{{(.*?)^\t\}},", extra, re.M | re.S)
        if group and server not in (229, 429):
            for name, floor, x, y in re.findall(r'\["([^"]+)"\] = \{ (\d+), ([\d.]+), ([\d.]+) \}', group[1]):
                pins.setdefault(name, (int(floor), float(x), float(y)))
        for floor, x, y in (*pins.values(), *GUIDE_PINS.get(server, {}).values()):
            if not (1 <= floor <= len(layout) and 0 < x < 1 and 0 < y < 1):
                raise ValueError(f"Invalid pin on instance {server}")
        points[server] = pins
    names = {}
    missing = set()
    for folder in ("MobLog_TrinityDB", "MobLog_ForeverDB"):
        files = sorted((ROOT / folder).glob("npcs-*.lua"))
        if not files:
            raise ValueError(f"Missing NPC catalog: {folder}")
        for path in files:
            for npc, name in re.findall(r'^D\.npcs\[(\d+)\]=\{("(?:\\.|[^"\\])*")', path.read_text(encoding="utf8"), re.M):
                names[int(npc)] = json.loads(name)
                if folder == "MobLog_TrinityDB":
                    missing.add(int(npc))
                else:
                    missing.discard(int(npc))
    return points, names, missing


def predecessors(quest):
    classic_previous = quest.get("classic_previous", 0)
    return quest["requires"] or ((classic_previous,) if classic_previous > 0 else ())


def quest_followups(quests):
    followups = {}
    for ident, quest in quests.items():
        for prior in predecessors(quest):
            if prior != ident:
                followups.setdefault(prior, set()).add(ident)
    return followups


def include_quest_chains(quests, others):
    known = {**others, **quests}
    followups = quest_followups(known)
    pending, visited = list(quests), set()
    while pending:
        ident = pending.pop()
        if ident in visited:
            continue
        visited.add(ident)
        pending.extend(followups.get(ident, ()))
        if ident not in known:
            quests[ident] = quest_record()
            quests[ident]["reference_only"] = True
            continue
        quest = quests[ident] = known[ident]
        pending.extend(predecessors(quest))


def link_quest_locations(quests, zones):
    # A quest with multiple providers cannot assign its coordinates to a specific NPC.
    by_npc = {}
    for source in (zones, quests):
        for quest in source.values():
            if len(quest["starts"]) == 1 and quest["points"]:
                kind, npc = next(iter(quest["starts"]))
                if kind == "n":
                    by_npc.setdefault(npc, set()).update(quest["points"])
    # Nearby reports of a stationary NPC often differ in the last decimal.
    # Keep one observed point only when every report agrees on map and vicinity.
    fixed = {}
    for npc, reports in by_npc.items():
        anchor = min(reports)
        if all(m == anchor[0] and abs(x-anchor[1]) <= 1 and abs(y-anchor[2]) <= 1 for m,x,y in reports):
            fixed[npc] = anchor
    for quest in quests.values():
        for key in ("starts", "ends"):
            points = set()
            for kind, npc in quest[key]:
                if kind != "n":
                    continue
                if zones and npc in FOREVER_NPC_POINTS:
                    points.add(FOREVER_NPC_POINTS[npc])
                elif len(quest["starts"]) == 1 and ("n", npc) in quest["starts"] and quest["points"]:
                    points.update(quest["points"])
                elif npc in fixed:
                    points.add(fixed[npc])
            if key == "starts" and not points:
                points.update(quest["points"])
            quest[key + "_points"] = sorted(points)


def enrich_retail_quests(quests):
    source = trinity.SOURCE / trinity.ARCHIVE.replace(".7z", ".sql").replace("TDB_full_", "TDB_full_world_")
    if not source.is_file():
        archive = trinity.SOURCE / trinity.ARCHIVE
        with archive.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != trinity.SHA256:
                raise ValueError("Unexpected Trinity source archive checksum")
        subprocess.run(["tar", "-xf", str(archive), "-C", str(trinity.SOURCE), source.name], check=True)
    related = {}
    tables = set(ENDPOINTS) | {"quest_template", "quest_template_addon", "quest_objectives"}
    for table, row in trinity.rows(source, tables):
        quest_id = int(row.get("quest") or row.get("QuestID") or row["ID"])
        quest = quests.get(quest_id) or related.get(quest_id)
        if quest is None:
            quest = related[quest_id] = quest_record()
        if table in ENDPOINTS:
            field, kind = ENDPOINTS[table]
            quest[field].add((kind, int(row["id"])))
        elif table == "quest_template_addon":
            prev = int(row["PrevQuestID"])
            if prev > 0:
                quest["requires"].add(prev)
        elif table == "quest_objectives":
            kind = {0: "n", 1: "i", 2: "o", 5: "n"}.get(int(row["Type"]))
            ident, count = int(row["ObjectID"]), int(row["Amount"])
            if kind and ident > 0 and count > 0 and row["Visible"] == "1":
                quest["objectives"].add((kind, ident, count))
        elif table == "quest_template":
            summary = row.get("LogDescription", "")
            if summary and summary != "NULL" and "$" not in summary:
                quest["summary"] = " ".join(summary.split())
    return related


def enrich_forever_quests(quests, inputs):
    classic = {ident: {"starts": set(), "ends": set(), "objectives": set()}
               for ident in quests if ident < 20000 and ident not in FOREVER_QUESTS}
    for table in sorted(CLASSIC_SOURCES):
        source = inputs[f"legacy-{table}.sql"]
        for _, row in trinity.rows(source, {table}):
            ident = int(row.get("quest") or row.get("startquest") or row["ID"])
            if ident not in classic:
                continue
            data = classic[ident]
            if table in ENDPOINTS:
                field, kind = ENDPOINTS[table]
                data[field].add((kind, int(row["id"])))
            elif table == "item_template":
                data["starts"].add(("i", int(row["entry"])))
            elif table == "quest_template_addon":
                data["previous"] = int(row["PrevQuestID"])
            elif table == "quest_template":
                overview = row.get("LogDescription", "")
                if overview and overview != "NULL" and "$" not in overview:
                    data["overview"] = " ".join(overview.split())
                for kind, field, suffix, limit in (("i", "RequiredItem", "Id", 6), ("n", "RequiredNpcOrGo", "", 4)):
                    for slot in range(1, limit + 1):
                        target = int(row[f"{field}{suffix}{slot}"])
                        count = int(row[f"{field}Count{slot}"])
                        if target and count > 0:
                            ref = "o" if target < 0 else kind
                            data["objectives"].add((ref, abs(target), count))
    for ident, data in classic.items():
        quest = quests[ident]
        objectives = {(kind, ident) for kind, ident, _ in data["objectives"]}
        # Match current Forever evidence before offering the older game facts as a reference.
        if not quest["starts"] & data["starts"] and not quest["objectives"] & objectives:
            continue
        quest["ends"].update(data["ends"])
        quest["classic_end"] = bool(data["ends"])
        quest["classic_objectives"] = data["objectives"] if not quest["objectives"] else set()
        quest["classic_overview"] = data.get("overview", "")
        prev = data.get("previous", 0)
        if not quest["requires"] and prev > 0:
            quest["classic_previous"] = prev


def lua(value):
    if type(value) is str:
        return json.dumps(value, ensure_ascii=False)
    if type(value) is bool:
        return str(value).lower()
    if isinstance(value, (tuple, list)):
        return "{" + ",".join(lua(entry) for entry in value) + "}"
    return str(value)


def generate():
    lines = [
        "-- SPDX-License-Identifier: GPL-3.0-only",
        "-- Instance references derived from MIT-licensed AllTheThings. Retain LICENSE-ATT.",
        "-- Raid map references: Copyright (c) 2026 Checkov23 and D4KiR, under GPL version 3.",
        "-- See LICENSE-DungeonMaps for the upstream terms.",
        f"-- ATT source commit: {att.COMMIT}; regenerate with tools/att/import_dungeons.py.",
        f"-- Forever instance update: ATT commit {RAID_COMMIT}.",
        "local _, ML = ...",
        "if ML.IsForever then",
    ]
    sources = pinned_inputs()
    inputs = {Path(entry["path"]).name: fetch_input(entry) for entry in sources}
    by_floor, by_instance = forever_map_floors(inputs)
    pins, npc_names, missing = boss_positions(inputs, by_instance)
    art = inputs["fdr-Minimaps.lua"].read_text(encoding="utf-8-sig").split("DR.MinimapArt = ", 1)[1]
    tiles_by_floor = att.Parser(art).expr().fields
    route_source = inputs["fdr-DefaultRoutes.lua"].read_text(encoding="utf-8-sig")
    default_routes = {match[1]: att.Parser(route_source[match.end():]).expr().fields for match in
                      re.finditer(r'^DR\.DefaultRoutes\["([^"]+)"\] = ', route_source, re.M)}
    # These boss stops are calibrated to the same Blizzard floor used by MobLog.
    ragefire_floors = {map_id: index for index, (map_id, _, _) in enumerate(by_instance[389], 1)}
    for stop in default_routes["ragefire"]["stops"].values:
        entry = stop.fields
        if entry["kind"] == "boss":
            pins[389][entry["name"]] = (ragefire_floors[entry["floor"]], entry["x"], entry["y"])
    stairs = inputs["sdm-DungeonData.lua"].read_text(encoding="utf-8-sig").split("SDM_DungeonStairs = ", 1)[1]
    floor_passages = map_passages(default_routes, att.Parser(stairs).expr().fields, by_instance)
    raid_routes = inputs["fdr-raid-DefaultRoutes.lua"].read_text(encoding="utf-8-sig")
    raid_art = inputs["fdr-raid-Minimaps.lua"].read_text(encoding="utf-8-sig")
    minimaps = {
        289: scholomance_minimap(default_routes["scholomance"], tiles_by_floor),
        2959: dalaran_minimap(default_routes["dalaran"], tiles_by_floor,
                             inputs["fdr-Pictures.lua"].read_text(encoding="utf-8-sig")),
        2970: minimap_instance(default_routes["drownedcity"], tiles_by_floor, {1029701: False, 1029702: "Ataal'Byzal"},
                               {"Gill": -264177, "Pyromancer Braxton": -260468}),
        2981: hyjal_minimap(source_table(raid_routes, 'DR.DefaultRoutes["hyjalsummit"] = ').fields,
                           inputs["fdr-raid-Pictures.lua"].read_text(encoding="utf-8-sig"),
                           inputs["maputils-hyjal-instances.lua"].read_text(encoding="utf-8-sig"),
                           inputs["maputils-hyjal-position.lua"].read_text(encoding="utf-8-sig")),
        3052: barrow_deeps_minimap(source_table(raid_routes, 'DR.DefaultRoutes["barrowdeeps"] = ').fields,
                                   source_table(raid_art, "DR.MinimapArt = ").fields),
    }
    # Parts of the Fallen Grove have no minimap coverage. Keep the known path
    # visible in these gaps so the encounter and passage still have context.
    for server, (key, floors) in FOREVER_MINIMAP_DUNGEONS.items():
        minimaps[server] = minimap_instance(default_routes[key], tiles_by_floor, floors,
                                            FOREVER_MINIMAP_NPCS.get(server, {}), (1029743,))
    map_source = inputs["native-Dungeons.lua"].read_text(encoding="utf-8-sig")
    forever_levels = {
        int(server): (int(low), int(high or low))
        for server, low, high in re.findall(
            r'^  \[(\d+)\] = \{\n    name = "[^"]+", short = "[^"]+", levels = "(\d+)(?:-(\d+))?"',
            map_source, re.M
        )
    }
    portrait_source = Path("tools/att/forever-dungeon-portraits.json")
    portrait_bytes = (ROOT / portrait_source).read_bytes()
    portraits = {int(npc): display for npc, display in json.loads(portrait_bytes).items()}
    if any(npc <= 0 or type(display) is not int or display <= 0 for npc, display in portraits.items()):
        raise ValueError("Invalid dungeon portrait")
    fallback_ids = set()
    for flavor, cache, version in (
        ("Camelot", ROOT / "tools/forever/source/att", 16001),
        ("Standard", ROOT / "tools/att-review", 120105),
    ):
        if flavor == "Standard":
            lines.append("else")
        lines.append("ML.DungeonIndex = {")
        instances, quests = extract(flavor, cache, version)
        if flavor == "Camelot":
            instances, quests = forever_instances(instances)
            unimplemented = set()
            _, zones = parse_instances(inputs["dungeon-quest-zones.lua"].read_bytes(), version,
                                       zones=True, unimplemented=unimplemented)
            unimplemented.difference_update(zones, quests)
            for ident, quest in quests.items():
                if ident in zones:
                    for field in ("starts", "requires", "maps", "points"):
                        quest[field].update(zones[ident][field])
            enrich_forever_quests({**zones, **quests}, inputs)
            for quest in (*zones.values(), *quests.values()):
                quest["requires"].difference_update(unimplemented)
                if quest.get("classic_previous") in unimplemented:
                    quest["classic_previous"] = 0
            for ident, (npc, description) in FOREVER_QUESTS.items():
                quests[ident]["ends"].add(("n", npc))
                quests[ident]["description"] = description
            for ident, (npc, summary) in FOREVER_DROWNED_CITY_STOPS.items():
                quest = quests.get(ident) or zones.get(ident)
                quest["ends"] = {("n", npc)}
                quest["classic_end"] = False
                quest["summary"] = summary
            include_quest_chains(quests, zones)
            link_quest_locations(quests, zones)
        else:
            include_quest_chains(quests, enrich_retail_quests(quests))
            link_quest_locations(quests, {})
        for key, entry in sorted(instances.items()):
            encounters = []
            known_members = set()
            for encounter, members in sorted(entry["encounters"].items(), key=lambda pair: abs(pair[0])):
                label = HYJAL[encounter][0] if flavor == "Camelot" and key == 2981 else ""
                loot = entry["drops"].get(encounter, set()).union(
                    *(entry["drops"].get(-npc, set()) for npc in members)
                )
                encounters.append((encounter, label, sorted(members), sorted(loot)))
                known_members.update(members)
            encounters.extend((-npc, "", [npc], sorted(entry["drops"].get(-npc, ())))
                              for npc in sorted(entry["legacy_npcs"] - known_members))
            name, area, server = ("", entry["area"], entry["server"])
            if key == 237:
                name, area = "The Temple of Atal'Hakkar", area or 1477
            level, max_level = entry["level"], 0
            if flavor == "Camelot":
                name, area, server = FOREVER_INSTANCES.get(key, (name, area, server))
                server = server or {246: 289, 316: 189}.get(key) or by_floor.get(entry["map"], 0)
                if not server and key in forever_levels:
                    server = key
                level, max_level = forever_levels.get(server or key, (level, 0))
                positions = pins.get(server, {})
                for index, boss in enumerate(encounters):
                    fallback_ids.update(boss[2])
                    pin = next((positions[npc_names[n]] for n in boss[2] if npc_names.get(n) in positions), None)
                    if not pin:
                        guide = GUIDE_PINS.get(server, {})
                        pin = next((guide[n] for n in boss[2] if n in guide), None)
                    if server in minimaps:
                        map_pins = minimaps[server][1]
                        pin = map_pins.get(boss[0]) or next((map_pins[-n] for n in boss[2] if -n in map_pins), None)
                    if pin:
                        encounters[index] = (*boss, pin)
                encounters.sort(key=lambda boss: boss[4][0] if len(boss) > 4 else 999)
            if not (entry["map"] or area or server or encounters or entry["quests"]):
                continue
            lines.append("    " + lua((key, name, entry["raid"], entry["map"], area,
                                        server, level, encounters, sorted(entry["quests"]), entry["icon"],
                                        entry["entrance_map"], max_level, sorted(entry["entrance_points"]))) + ",")
        lines.append("}")
        lines.append("ML.DungeonQuests = {")
        followups = quest_followups(quests)
        for ident, quest in sorted(quests.items()):
            if flavor == "Camelot":
                fallback_ids.update(n for kind, n in quest["starts"] | quest["ends"] | quest["objectives"] if kind == "n")
            faction = next(iter(quest["factions"])) if len(quest["factions"]) == 1 else 0
            fields = (
                quest["level"], faction, sorted(quest["starts"]), sorted(quest["ends"]),
                sorted(quest["requires"]), sorted(quest["maps"]), sorted(quest["objectives"]),
                quest.get("description", ""), quest.get("summary", ""),
                quest.get("classic_end", False), sorted(quest.get("classic_objectives", ())),
                quest.get("classic_previous", 0), quest.get("classic_overview", ""),
                quest["starts_points"], quest["ends_points"], sorted(followups.get(ident, ())),
            )
            if quest.get("unlock_item") or quest.get("reference_only"):
                fields += (quest.get("reference_only", False),)
                if quest.get("unlock_item"):
                    fields += (quest["unlock_item"],)
            lines.append(f"    [{ident}]=" + lua(fields) + ",")
        lines.append("}")
        if flavor == "Camelot":
            lines.append("ML.DungeonPortraits = {")
            for npc in sorted(portraits):
                lines.append(f"    [{npc}]={portraits[npc]},")
            lines.append("}")
            lines.append("ML.DungeonNPCNames = {")
            for npc in sorted(fallback_ids & missing):
                lines.append(f"    [{npc}]=" + lua(npc_names[npc]) + ",")
            lines.append("}")
            lines.append("ML.DungeonMapFloors = {")
            for server, floors in sorted(by_instance.items()):
                lines.append(f"    [{server}]=" + lua(floors) + ",")
            lines.append("}")
            lines.append("ML.DungeonMinimapFloors = {")
            for server, (floors, _) in minimaps.items():
                lines.append(f"    [{server}]=" + lua(floors) + ",")
            lines.append("}")
    lines.append("end")
    lines.append("ML.DungeonFloorPassages = {")
    for source, passages in sorted(floor_passages.items()):
        lines.append(f"    [{source}]=" + lua(sorted(passages)) + ",")
    lines.append("}")
    output = ("\n".join(lines) + "\n").encode()
    (ROOT / "MobLog/DungeonData.lua").write_bytes(output)
    manifest = {
        "raid_source": RAID_SOURCE.as_posix(),
        "raid_url": RAID_URL,
        "raid_sha256": RAID_SHA256,
        "portrait_source": portrait_source.as_posix(),
        "portrait_sha256": hashlib.sha256(portrait_bytes).hexdigest(),
        "supplemental_inputs": sources,
        "map_license_sha256": hashlib.sha256((ROOT / "MobLog/LICENSE-DungeonMaps").read_bytes()).hexdigest(),
        "generator_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "output_sha256": hashlib.sha256(output).hexdigest(),
    }
    (ROOT / "MobLog/dungeon-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", newline="\n",
                                                      encoding="utf-8")


if __name__ == "__main__":
    generate()
