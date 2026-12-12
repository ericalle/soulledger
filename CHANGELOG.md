# SoulLedger changelog

## 0.1.0
First release.
- Every Soul Shard remembers whose soul it holds. The target is read when Drain Soul or Shadowburn is cast,
  and a shard that arrives while that cast is live belongs to it, including shards that drop on a damage tick.
- Shards are followed by item GUID, so moving them, banking them and logging out keep the soul.
- The shard's tooltip names the soul, with the kind of kill, the place and the date. Players show class and level.
- Color by source, on the tooltip line, in chat and as a border on the bag icon (default bags and Bagnon):
  gray, white and green for regular creatures by level against yours, teal for rares, blue for elites, purple
  for dungeon and raid elites, orange for dungeon bosses, gold for raid bosses, red for players.
- Inside dungeons and raids, where the game hides names from addons, the name is asked for with a hidden
  whisper to yourself. Bosses are named from the encounter, and anything left over from the game's damage
  meter after the fight.
- Keepers: mark a shard to hold on to, and get a warning when one is spent.
- Healthstones and Soulstones say whose soul they were made from. Chat says which soul summoned your demon.
- `/shards` opens the ledger: your bags by color, lifetime counts, most harvested, players, recently spent.
