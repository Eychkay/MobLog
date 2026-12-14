# MobLog source

Public source: https://github.com/Eychkay/MobLog

Source version: **1.28** for WoW Forever. The release manifest identifies the
exact repository commit. The package contains `MobLog` and `MobLog_ForeverDB`
with editable Lua and their license and attribution notices.

The repository includes the addon, generated catalog source, original artwork,
importers, editable intermediate loot data, manifests and packaging script.
Large original inputs are fetched separately at the versions recorded below.
They are not loaded from the Internet by the addon.

## Pinned upstream inputs

- TrinityCore **TDB1210.26091**:
  https://github.com/TrinityCore/TrinityCore/releases/tag/TDB1210.26091
  Archive: `TDB_full_1210.26091_2026_09_09.7z`.
  SHA-256: `fc5513334d7534a19f533124a95910193c8150379e5ed8d0db3e547ac2c5a3f5`.
- Selected AllTheThings source at commit
  `5ee014cf4cf4c9e4d4c8f3c0d2333e3ac695ad07`:
  https://github.com/ATTWoWAddon/AllTheThings/tree/5ee014cf4cf4c9e4d4c8f3c0d2333e3ac695ad07
  Exact input paths and SHA-256 hashes are recorded in
  `MobLog_TrinityDB/att-manifest.json` and `MobLog/map-manifest.json`.

- The dungeon and raid index in `MobLog/DungeonData.lua` uses that ATT
  snapshot and newer pinned Forever instance and zone files. Their URLs and
  checksums are recorded in `MobLog/dungeon-manifest.json`. Both snapshots use
  the bundled AllTheThings MIT license.
- Dungeon quest relationships and map locations use the pinned ATT instance
  and zone records and TrinityCore inputs. Linked quests can extend into
  outdoor zones. The Drowned City quest route was cross-checked against
  [PullCall](https://pullcall.com/forever/db/quest/95770-locating-the-lost-city)
  and [ForeverDB](https://www.foreverdb.app/en/forever/quests/96078/a-tale-spun-around-the-fire).
  Forever quests can also show historical quest targets and turn-ins from
  pinned AzerothCore world tables where their quest sources agree. These are
  marked as Classic references. Onyxia quest routes were cross-checked
  with [Forever Quest Log](https://foreverquestlog.com/quests/7490/).
- Forever's legacy dungeon floors use client texture references published by
  [Noobs Forever Dungeon Mapper](https://github.com/rickbme/noobs-forever-dungeon-mapper/tree/1a9554b88c7fd7d476b9fbdaace5b710b17917d7).
  Boss coordinates also use [OpenMap](https://github.com/openmap-world/openmap/tree/c57b2f83c0ed986cc2c2aefb5cff3a64d1e4faee)
  data from the same snapshot. See `MobLog/LICENSE-DungeonMaps` for both
  licenses. Additional floor and location references come from the dungeon
  guides at [Forever Guide Hub](https://foreverguidehub.com/blog/), including
  [Scarlet Monastery](https://foreverguidehub.com/blog/scarlet-monastery-wow-forever/).
  Boss names are matched against the two bundled NPC catalogs. Blizzard's map
  textures load from the game client. The addon bundles no map artwork.
  Client artwork references for Onyxia's Lair were checked against the
  [WoW community listfile](https://github.com/wowdev/wow-listfile).
- Scholomance and the nine new Forever dungeons use Blizzard's minimap textures by file ID.
  Dalaran's Underbelly uses a schematic floor plan based on room and route
  coordinates. The Fallen Grove in Blackmaw Hold
  shows routes where minimap tiles are unavailable. Tile placements, routes, and
  approximate marker and floor-passage coordinates come from the
  [MIT-licensed Forever Dungeon Routes v1.5.6 data](https://github.com/Checkov23/ForeverDungeonRoutes/tree/8ce7b6b175f4cb69e333b12ef604b7faa284291b).
  Ragefire Chasm uses the boss positions calibrated to its Blizzard map from
  the same source.
  Some classic floor passages use calibrated coordinates from
  [MIT-licensed SimpleDungeonMap](https://github.com/Babilounet/SimpleDungeonMap/tree/b41181588b98391e160a0bd25531de45e5360381).
  The Barrow Deeps and Hyjal Summit use Blizzard minimap references and
  encounter positions from
  [Forever Dungeon Routes v1.7.0](https://github.com/Checkov23/ForeverDungeonRoutes/tree/10e1ba4c2b507617440a3b0a7f52ecd519f7766a)
  and [MapUtils](https://github.com/d4kir92/MapUtils/tree/17287ba542bd7bd731b27673a1b52ef671ebf71a).
  Hyjal's marker coordinates are projected onto the bounds of its four
  minimap floors. The raid map contributions are distributed under GPL
  version 3. See `MobLog/LICENSE-DungeonMaps` for the upstream license texts.

Original GPL/MIT texts and attribution remain included in the addon directories.
The source fetcher checks the pinned hashes before accepting downloaded inputs.

## Rebuild

Clone the repository and check out the commit linked in the release manifest. Python 3.11 or newer
is required. Regenerating the catalog also requires `tar` with `.7z` support.

```sh
python tools/fetch_sources.py
python tools/att/import_att.py
python tools/att/import_maps.py
python tools/att/import_dungeons.py
python tools/trinity/import_catalog.py
python tools/build_release.py --client forever
```

The first command downloads the pinned source inputs. Remaining commands can run
offline after those inputs are available. SQL is parsed as data, never executed.
For a Forever ZIP of the checked-in addon files, run
`python tools/build_release.py --client forever`.

An optional complete offline source archive can be built explicitly with
`python tools/build_release.py --client forever --with-source` after fetching the source inputs.
Normal releases create the installable ZIP. The release manifest identifies
the matching public source. The addon runs without ATT or Python.

## Forever catalog

The Forever package contains `MobLog` and `MobLog_ForeverDB`.
The client selects its own catalog automatically. The Forever catalog uses the
pinned ATT commit above, specifically `db/Camelot/`, for NPC references, possible
drops and UI-map locations. Shared NPC names and creature types are taken from
the checked-in Trinity-derived NPC source. Retail loot, display IDs and spawn
geometry are excluded. Both GPL/MIT notices remain included. Exact input hashes
and coverage are recorded in `MobLog_ForeverDB/forever-manifest.json`.

```sh
python tools/forever/import_catalog.py --fetch
python tools/build_release.py --client forever
```

The first command fetches and verifies the pinned Forever inputs, then rebuilds
the separate catalog. It does not require ATT to be installed.
