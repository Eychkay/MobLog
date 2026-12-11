# MobLog Forever catalog

GPL-2.0-or-later. Shared creature names/types derive from TrinityCore TDB1210.26091; retain COPYING-TrinityCore.
Forever NPC, loot and map references derive from the MIT-licensed ATT Camelot snapshot 5ee014cf4cf4c9e4d4c8f3c0d2333e3ac695ad07; retain LICENSE-ATT.
The original MIT copyright notice is reproduced in full in LICENSE-ATT.

Time-Lost Battalion NPC names and IDs were verified using individual Forever NPC records for [Basaltus](https://www.wowhead.com/forever/npc=250080), [Vaelorian](https://www.wowhead.com/forever/npc=250081), and the [Time-Lost Battalion Controller](https://www.wowhead.com/forever/npc=263564). Encounter and loot-source references come from [ATT Camelot](https://github.com/ATTWoWAddon/AllTheThings/blob/ee4b98f87dca3004f2586477678fb4fdff57b57d/db/Camelot/Categories/Instances.lua#L847).

No Retail loot, display IDs or spawn geometry is imported. Missing names/types remain unknown until the game provides them. Catalog coverage may be incomplete or conditional.

Source: https://github.com/Eychkay/MobLog
Rebuild: python tools/forever/import_catalog.py --fetch
