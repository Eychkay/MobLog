# MobLog — Retail / Midnight and Forever

MobLog is an account-wide bestiary for personal NPC encounters, recorded kills,
observed loot, character contributions, collection ranks and locations. It also
includes an optional bundled creature/loot catalog for discoveries still ahead.

## Install and open

Copy **MobLog** and **MobLog_TrinityDB** from **MobLog-1.27.zip** into
World of Warcraft/_retail_/Interface/AddOns/. Restart WoW after updating.
For Forever, install **MobLog** and **MobLog_ForeverDB** from
**MobLog-1.28-Forever.zip** into `_forever_/Interface/AddOns/`. It appears as
**WorldLog** in-game. Restart WoW after updating.
Use the package matching your client. Each package contains two addon folders. No external addon or library is
needed. Personal records and preferences are preserved.

Open with /moblog, /ml or the minimap button. The Mobs, Items, Session and Areas
pages offer search, sorting, account-wide character breakdowns, class colors,
interactive model previews and navigation between creatures and observed items.
In Forever, `/worldlog` also opens the journal.

## Plan dungeon and raid runs in Forever

Open **Dungeons** to browse the 28 dungeons and three raids in the bundled
Forever index. Explore floors, switch levels from map markers where available,
and select encounters to see possible loot alongside your recorded finds.
Dalaran's Underbelly uses a schematic floor plan.

The instance cards show the current character's completed and open quests,
the other faction's quest count, and recorded coin loot across sessions.
Hover to see shared quests. The **Quests** tab shows objectives, known
quest-givers and turn-ins, map links, and quest chains where data is available.

## Share finds in game

Open **Share finds** in the main window or type `/ml share`. Both players need
MobLog on the same WoW edition and must stay online during the transfer.

1. In **Send finds**, choose recorded loot sources, creatures and encounter
   locations, or ore, herb, and fishing spots. Use **Find or zone** to narrow the
   list and **Select shown** to select the matches. Click a category heading to
   expand it, or use its checkbox to select the whole category.
2. Enter the recipient's **character name** in Retail. Use **Name-Realm** for a
   different realm. In Forever, enter their **first and last name** separated by
   a space. Optionally name the package or enable **Include gathered
   quantities**, then click **Offer to player**.
3. The recipient opens **Transfers** and clicks **Accept**. Both players can
   follow the progress or cancel. **Transfers with more than 1,000 finds may take
   a while.** Keep both characters logged in until delivery finishes.
4. The recipient clicks **Review finds**, checks the new entries they want, and
   clicks **Import selected**. MobLog skips finds the recipient already knows.

Imported loot sources appear in **Items → Item catalog → Imported sources**.
Creature coordinates are listed under **Details & Places → Imported creature
locations**. Imported gathering spots appear on the world map and minimap when
enabled in MobLog's settings. Imported records are labeled and kept separate from
your personal encounter and loot statistics.

To remove imported records, open **Imported finds**, choose a package or search
for individual entries, then click **Remove → Confirm removal**. To remove the
entire package, choose it in the dropdown and click **Undo this import →
Confirm removal**.

## My inventory

Open **Items → My inventory** to search the recorded holdings of your characters
by item name or ID. Use the category tabs and their detail filters to browse
weapons, armor slots, and other item types. Filter by character or storage
and select an item to see quantities, storage locations, and when they were
checked. The coin balance follows the character and faction filters.
Hover or click it to see the breakdown by character and shared bank. Item tooltips show
totals for each recorded character and quantities by storage location, including
recorded bank tabs. The shared bank is listed once. Toggle this under
**Show inventory counts on item tooltips**.

Use the **List** or **Grid** dropdown under **Recorded items** to change the
layout. MobLog remembers your choice. Select **On cooldown** to show items with
an active cooldown. MobLog records cooldowns reported by WoW for items carried
or equipped on the current character. A recorded cooldown continues to count
down in My inventory after you switch characters.

**My inventory** defaults to **Own faction**. Choose **All factions** to include
every recorded character. Character names use class colors, and opposing
characters are labeled. Item tooltips default to **All factions** and have their
own setting under **Options → AddOns → MobLog → Inventory factions in item
tooltips**. Log in once on an older character to record their faction.

Bags, equipped items, and carried money are recorded during play. Open each
character's bank to record its contents. Shared storage is included once when
the client makes it available. The **Item catalog** links to recorded holdings,
and inventory entries link to their drop sources.

## Crafting plans

Select a recipe in your profession window and click **Plan materials**. Open
**Items → Crafting plans** or type `/ml plan` to return to the plan. Add more
recipes and set the number of crafts for each. If a required slot has several
variants, choose the item and rank under **Reagent choices**. Click a planned
recipe for its ingredients or choose **Entire plan** to total shared ingredients.

**Bags** shows your current bag count when available. **Collect** shows recorded bank
stock and transferable copies from same-faction characters. Retail checks the
realm as well. Hover for recorded quantities, locations, scan times, and any
transfer restrictions. Log in or open the bank again when binding status needs
a fresh scan. Use **Track missing** to follow shortages under **Farm goals** as
your stock changes. Left-click a material for its inventory breakdown or
right-click for drop and gathering sources.

In the Auction House, open **MobLog** to see an ingredient grid grouped by recipe.
The selected recipe appears first and gets first use of any shared materials.
The number on each icon shows how many are missing. Fully covered ingredients
are dimmed and marked with a check. Click a missing ingredient to see its
needed, covered, and missing quantities at the top and auction listings on the
right. Click the material again to refresh the listings. Select an auction or
enter a commodity quantity and click **Buy**. MobLog opens the item's native purchase
view so you can review the current price and confirm there.

## Bestiary album

Switch between List and Album in the Mobs page. Album cards show known names
for undiscovered creatures and support Hostile, Non-hostile, Undiscovered and
Unknown attitude filters alongside search, area, type and collection rank.
Open a card to inspect the creature on a parchment double-page spread, with
interactive 3D models, loot and character records. Previous and Next browse
the filtered album. The list offers a larger model preview, Details & Places
and More details to open the same double-page view. Back to list restores
your selection, filters and scroll position.

## Discovery seals

Discovery goals are selected automatically for the current client. Retail has
530 seals and Forever has 359, across 40 series, plus previously earned retired
goals. Distinct-NPC goals use the matching catalog population with a 20 percent
balancing margin, rounded down to a supported milestone. This is not proof that
every listed NPC is currently available. Retail uses the Trinity TDB1210.26091
population; Forever uses the incomplete pinned ATT Camelot references.

| Distinct discoveries | Retail maximum | Forever maximum |
|---|---:|---:|
| All NPCs | 50,000 | 2,500 |
| Beasts | 5,000 | 250 |
| Humanoids | 5,000 | 2,500 |
| Undead | 5,000 | 150 |
| Demons | 3,500 | 75 |
| Dragonkin | 3,500 | 50 |
| Elementals | 5,000 | 100 |
| Giants | 750 | 20 |
| Mechanicals | 5,000 | 20 |
| Aberrations | 3,500 | 20 |
| Critters | 2,500 | 3 |

Rare and elite discovery goals use their recorded classification populations.
Boss and attitude populations are not complete in these sources: those series
use broader client-scaled goals rather than claiming a verified subtype count.
Repeatable combat series remain at up to 2,500,000 total recorded kills and
100,000 kills per creature type. Recorded kills do not guarantee personal killing
blows. Each original NPC ID counts once for distinct discoveries, independently
of visual grouping and kill ranks. Catalog-only entries, provisional placeholders
and manual attitude overrides do not grant discovery credit.

The **Combat** category includes separate goals for kills of distinct rares,
elites, and bosses. **Items & loot** tracks different item IDs found through
creature loot or gathering, as well as loot quantities and finds recorded as
Rare, Epic, or Legendary. **Gathering & fishing** tracks different gathered items
and quantities recorded from mining, herbalism, and fishing. Item goals use
personal records of observed loot and gathering, across your characters.

Use the category and status dropdowns to find earned or in-progress seals.
Fifty cards are displayed per page.
Previously earned goals retired by new limits remain visible as earlier goals;
unearned retired goals disappear. Saved awards and their dates are preserved.

Regenerate the population snapshot after updating either catalog with
`python tools/trinity/build_discovery_limits.py`. It writes the small shared
`DiscoveryLimits.lua` file, so the addon need not load a catalog to select goals.

Existing personal records are credited silently as "From previous records".
Creature seals require a readable creature type; missing types can be filled by
later encounters or readable metadata. Newly earned seals record the date,
character and completing find. Click a newly earned seal to open the encounter
or item that completed it.
Discovery notifications can be disabled directly on the Discoveries page.

## Personal notes and map notes

Use **Add note** in the creature details from the list or album to save a private
note for that NPC ID. Save an empty note to remove it.

On the world map, **Shift + right-click** to write a note at the clicked location.
Search by name or NPC ID, then choose a creature in the dropdown. The dropdown
suggests your current target. The link is optional. The mark appears on its original map and, when
linked, in the NPC's Details & Places. Right-click a pin to edit it, Shift +
right-click to remove it, or left-click a linked pin to open the creature entry.

## Locations

Seen in identifies the latest named personal encounter area. Found in identifies
known habitats when no personal area exists; +N indicates additional known areas.
The creature-list tooltip separates Your encounters from Known habitats.
Mobs and Items support All locations, Your encounters and Known habitats in the
world/region/area navigation. Changing source resets the geographic selection.
Personal discoveries and known spawns stay separate. Supported locations open a
map; only verified, supported coordinates can place a waypoint. A dungeon-map
entry point does not establish the NPC's exact floor or live location.

## Gathering locations

Mining, herbalism, and fishing add small markers to the world map and minimap.
Fishing spots use your character's approximate position when fishing loot appears.
The world map uses the recorded item's icon when MobLog can identify it.
Minimap markers are hollow rings with a small item icon in the upper-right corner,
leaving the center transparent for WoW's live tracking dots. Hover over a marker
for approximate coordinates, gather or catch count, and recorded item quantities. The two
maps have separate visibility settings under **Options → AddOns → MobLog**.

Select a gathered item in the **Item catalog** to see its **Gathering sources**.
The source rows show the recorded amount at each location and can set waypoints
on supported maps. Existing markers gain item quantities from new gathers.

## Background work and search

Prepare catalog in the background is enabled by default and starts five seconds
after login or UI reload. The existing single catalog prepares in timer batches,
slower when hidden, and pauses in combat. Disable the setting to prepare only
with the bestiary open. Initial Lua file parsing is synchronous and can still
briefly pause the client; this is not parallel-thread loading.

Prepare search manually indexes missing item names and rarities. Continue item
scanning in the background is enabled by default, so a started job can continue
with the window closed or while searching. Pause stops it. Combat pauses it;
there is at most one item per timer turn and eight pending requests. Existing
search membership uses a published metadata snapshot rather than a per-response
whole-list rebuild. Saved metadata is language-specific.

Up to three bounded passes handle unresolved item data. Scan finished is distinct
from Search index complete: failed or unavailable responses can leave names or
rarities unresolved. Retry missing checks them again. The total is not reduced
to manufacture 100 percent; numeric ID searches still work without readable names.

## Session history and gold

Open **Session** with `/ml session` to see current kills, discoveries, observed
loot, rank unlocks, and gold changes. Sessions are saved when you log out or
reload. In **History**, choose **Per session** to compare up to 12 sessions per
page and click a session to see its carried gold over time. **All sessions**
shows cumulative net gold across recorded sessions for the selected characters.

**By source** breaks down recorded gold inflow. Click **Open-world loot** or
**Dungeon loot** to expand the recorded zones or dungeons. **By location** shows
money in, money out, and net by the place where your balance changed. Unmatched
inflow appears under **Other**. Mail and bank movements may include transfers.

## Tracking and collection

- Open world: readable selected targets, nameplates, mouseover and focus can
  record Seen entries. Target-only sightings and automatic capital-city mode
  are optional and disabled by default. Death recognition is best effort under
  client restrictions; loot and manual confirmation provide additional methods.
- Dungeons/raids: NPCs are recorded through readable loot sources only. Targeting
  does not create Seen placeholders. Missing available details are queried after
  leaving. Catalog facts do not create kills, sightings or loot observations.
- Loot percentages are observed drop occurrences divided by recorded kills,
  including personal sample limitations. A stack counts as one occurrence;
  opening a loot window does not prove bag receipt or a personal killing blow.
- Grouped collection ranks are Bronze 50, Silver 250, Gold 1,000 and Master 5,000
  recorded kills. Existing records count. Original NPC loot statistics remain
  separate. Pin hunt targets, maintain item wishlists, and review session progress.
- Newly earned collection ranks save their achievement date account-wide. Dates
  appear in creature details and list tooltips; older undated ranks are identified.
- Areas summarizes personal records, not a guaranteed complete zone checklist.

## Data, licenses and source

The catalog has 227,633 NPC templates, 31,375 NPC-linked item IDs and 258,748 known
spawn records for 28,931 NPCs. Coverage remains incomplete and includes historical
or conditional variants. Compact indexes provide habitat memberships for 24,502
NPCs and 451 area keys; another index provides 333 dungeon-map entry points.
These are derived from the same pinned data, not newly observed progress.

Original MobLog code is GPL-2.0-or-later. The combined 1.28 Forever release
includes GPLv3 raid map data and is distributed under GPL-3.0-only. See LICENSE,
NOTICE.md, SOURCE.md and the bundled license texts. The release manifest links
the matching source commit at https://github.com/Eychkay/MobLog. Pinned source
inputs and rebuild instructions are documented in SOURCE.md.
ATT does not need to be installed.

## Releases

Choose your client on [CurseForge](https://www.curseforge.com/wow/addons/moblog/files/all).
Install both included addon directories. Do not install GitHub's automatic
"Source code" ZIP directly into your AddOns folder.

**Forever 1.28** · [Changelog](publishing/changelog-1.28.md) · [Release notes](publishing/release-notes-1.28.md)

**Retail 1.27** · [Changelog](publishing/changelog-1.27.md) · [Release notes](publishing/release-notes-1.27.md)

## Forever

The Forever release targets Forever 1.60.1
(interface 16001). Install `MobLog` and `MobLog_ForeverDB` in the Forever AddOns
folder and restart the game. Retail continues to use `MobLog_TrinityDB`.
Each client selects its own catalog; records remain in that client's saved data.

The Forever catalog uses separate creature, loot and map references. Coverage is
incomplete: some names and creature details require a personal encounter before
the game can supply them. Instances remain loot-based only.
