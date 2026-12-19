# SoulLedger

A World of Warcraft: Forever addon for warlocks. Every Soul Shard in your bags remembers whose soul is in it:
the creature or player you drained it from, where, and when. Shards are color coded by what they came from, so
you can see at a glance which ones are worth keeping.

WoW Forever only (interface 16001).

## What it does

- **Names every shard.** Hover a Soul Shard and its name in the tooltip reads "Soul of Defias Pillager" in the
  color of its category, with the kind of kill, the zone and the date underneath. Player kills show class and
  level. This is the tooltip only: bag search and chat links still see a Soul Shard.
- **Colors them.** The name in the tooltip, the chat line and a border on the bag icon all use the same color.
  Borders show in the default bags and in Bagnon.
- **Follows the shard.** Moving a shard, banking it or logging out does not lose the soul.
- **Keepers.** Mark a shard you want to hold on to. It gets a star, and you get a loud warning if it is spent.
- **Carries the soul on.** A Healthstone or Soulstone says whose soul it was made from, and chat tells you
  which soul summoned your demon.
- **A ledger.** `/shards` opens a window with your bags grouped by color, lifetime counts, the creatures you
  have harvested most, the players whose souls you have taken, and the last souls you spent.

## Colors

| Color | Soul |
|---|---|
| No border | Unknown, or captured before the addon was installed |
| Gray | Regular creature 3 or more levels below you |
| White | Regular creature around your level |
| Green | Regular creature 1 or more levels above you |
| Teal | Rare or rare elite |
| Blue | Elite |
| Purple | Elite in a dungeon or raid |
| Orange | Dungeon boss |
| Gold | Raid boss or world boss |
| Pale red | Player below your level |
| Red | Player at your level or higher (a skull mark if their level showed as a skull) |

## Names inside dungeons

Inside dungeons and raids the game hides creature names from addons. SoulLedger gets them by sending a whisper
to yourself that the game fills in with your target's name, and hides that whisper from your chat. It only does
this inside instances, never more than twice in ten seconds, and never during a boss fight (bosses are named
from the encounter). `/shards whisper off` turns it off; dungeon shards then keep their color but most stay
unnamed.

## Install

**WowUp (updates itself).** Open WowUp, go to *Get Addons*, click *Install from URL*, paste
`https://github.com/ericalle/soulledger`, and pick the WoW Forever client.

**Zip file.** Download `SoulLedger-x.y.z.zip` from https://github.com/ericalle/soulledger/releases/latest and
extract it into your AddOns folder:

- Windows: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
- Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`

You should end up with `Interface\AddOns\SoulLedger\SoulLedger.toc`.

## Commands

| Command | What it does |
|---|---|
| `/shards` | Open or close the ledger window |
| `/shards list` | List the shards in your bags in chat |
| `/shards used [n]` | The last souls you spent |
| `/shards keep [n]` | Mark the shard under your mouse (or number n from the list) as a keeper, or unmark it |
| `/shards icons on\|off` | Colored borders on shard icons |
| `/shards title on\|off` | Rename named shards to "Soul of ..." in their tooltip |
| `/shards announce on\|off` | Chat lines when a soul is captured or spent |
| `/shards whisper on\|off` | The hidden whisper that names dungeon souls |
| `/shards stats` | Souls captured and spent |
| `/shards status` | Version and what the addon is waiting on |
| `/shards debug` | Print what the addon sees as you cast |

## Known limits

- A shard that arrives with no Drain Soul or Shadowburn to explain it stays unknown. The addon does not guess.
- Chain pulling in a dungeon can leave some souls unnamed, or listed as "one of" the creatures in the pull.
- A mouseover-macro cast inside a dungeon gets no name.
- Stones are recognized by their English names.
- Shards you already had when you installed the addon have no soul on record.

## Development

`python3 tools/mock_test.py` runs the addon against a small stand-in for the game client (needs `pip install lupa`).
`./install.sh` copies the addon into a local WoW Forever install on a Mac.

To release: set the version in `SoulLedger/SoulLedger.toc` and `ns.VERSION` in `SoulLedger/Core.lua`, add a
section to `CHANGELOG.md`, commit, then push a matching tag (`v0.1.0`). The release workflow builds the zip and
the `release.json` WowUp reads.
