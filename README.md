# Goblin Eye Enemy Radar

Enemy Radar lists the enemies WoW Forever exposes through nameplates, in estimated range order outside combat, with click-to-target rows. Each row shows the enemy's name, estimated distance, a health bar with a thin mana, energy or rage strip under it, level and class or creature type, and an active cast or channel. The window holds up to 20 same-size rows in one fixed-width column. Empty positions stay blank. The header counts every detected enemy.

1. Copy the `GoblinEyeTargetWatch` folder into `World of Warcraft/_forever_/Interface/AddOns`.
2. Restart WoW and enable **Goblin Eye Enemy Radar** on the AddOns screen.
3. Turn on enemy nameplates in WoW. `/gewatch targets` (or `/gewatch all`) shows clickable rows, `/gewatch players` lists only enemy players, and `/gewatch radar` is a display-only view.

The radar uses the nameplates WoW makes available under your current settings. Actual detection depends on the client, terrain and unit type. Hostile focus, bosses and arena opponents can appear beyond nameplate range. `/gewatch distance` reports the general and player distance settings, and `/gewatch distance <yards>` (out of combat) asks WoW to raise them so more enemies get plates; WoW may cap the value, and the reply shows what it kept. `/gewatch status` reports enemy nameplate visibility, detected and attackable plate counts, and the number of visible rows.

If an earlier version changed your settings, choose your preferred Enemy Unit Nameplates and Show Offscreen Nameplates settings in WoW. The update keeps your current game settings, since earlier versions did not record the previous values.

Drag the title strip between fights to move the window. The title stays on-screen. Rows can extend past the bottom edge if you place it low. `/gewatch` toggles the window, and `/gewatch reset` restores its position. Visibility, position, the view and every option are saved per character.

## Options

Open **Options → AddOns → Goblin Eye**, or type `/gewatch options`. The page covers the window layout, which enemies to list, targeting and ready rows, world markers, alerts, and the grudge list. Window changes made during a fight apply when it ends.

## Team focus

With the radar open in a group, in a battleground or the open world, a visible enemy player with a unique lead and at least two observed allies targeting them receives TEAM TARGET after two consecutive one-second samples. Your own vote is excluded. Each matched row shows teammate names and a count. Only the team target gets a world callout. Type `/gewatch team` for the full enemy-to-teammate list. The latest 900 changed samples or 30-second heartbeats are retained per character in `teamFocusLog`; in the open world, only while enemy players are in view. Use `/gewatch focuslog` for the latest sample. Reload or log out to write the file to disk.

## Healer watch and reinforcements

No setup. Healers come from WoW's group role; in a battleground from the scoreboard: the listed spec, or, where the spec is blank, healing at least 1.5 times damage and at least a quarter of the match's top healing; or from habit: a teammate seen with a target in at least 15 samples who had a teammate targeted in at least 55% of them. Enemy healers listed by the scoreboard are tagged **Healer** on their rows. When two or more visible enemy players target the same allied healer for two one-second samples, their rows show **On healer** and the title strip shows `2 on healer`. The call clears after two samples without it. When three or more enemy players new to the radar appear within four seconds, the title strip shows `+3 incoming` for a few seconds. In the open world during a fight, one newcomer is enough. An enemy on any other teammate shows `→` and the teammate's first name on its row. A name counts as new after 30 seconds out of view. Both work in the open world and in battlegrounds. The focus log lists the healers found and how.

Your selected enemy is never pushed off a full list. If every row is held during a fight, its name, health and cast show in a gold strip above the title until a row opens.

## Targeting from the window

Same-named NPCs appear together in an expanded card. Its heading shows their name once, and each member has its own world number, health, range and cast. Single enemies use their usual row.

Click a row to select a contact through an available unit reference or by name. Shared names cannot identify an individual enemy. **Cycle same-named packs** is on by default. Outside combat, clicks on any member row share a cycle through the copies identified by focus, boss, arena, pet or group targets. Unidentified copies get one shared exact-name selection in that cycle. **Pack · name only** means WoW chooses a matching copy. Combat freezes the buttons, so prepared pack rows use the exact-name action. The YOUR TARGET badge follows the actual target. Disabling pack cycling restores the individual row actions.

With pack cycling off, **Shared name · any copy** targets a matching enemy chosen by WoW. **Previous target** recalls your last target. WoW Forever 1.60.1 blocks clickable enemy nameplates at fixed screen positions, so a row cannot target one particular copy of a shared name.

Enemy players and anything targeting you always get a row, even when nearer mobs fill the list: out of combat they take the farthest mobs' rows, and during a fight with every row held they take the lowest mob row, which then tracks only. The voice listens to every enemy in view, with a row or not. Enemies stay in their rows during combat as distances change and other enemies come or go. A departed enemy leaves a gap that a new arrival can use. WoW locks targeting buttons during a fight, so a row stays clickable when its prepared action still matches the enemy. You can target track-only enemies from their world nameplates. After combat the list sorts by range and closes gaps.

Before a fight, the addon can prepare extra buttons for names seen in the last ten minutes. A matching arrival can take its prepared slot if the slot is free. Use `/gewatch spares <0-12>` to set how many to prepare. The header counts all detected contacts, including those beyond the 20 visible positions.

Match a row to the outlined number above the enemy’s nameplate. Hovering pulses the row’s armor-colored glow. Gold brackets close around the nameplate, a ring expands, an arrow bounces, and the number grows. Your current target has an amber background, a gold outline and a YOUR TARGET badge. Hovering an empty position has no visual effect. Right-click a row to keep its contact in that position as the list sorts or fills. Right-click it again to release it.

The title strip has a steady green light and a thin green underline. Above it, an alert strip appears only when needed: a red **ON YOU** count while enemy players target you, and the voice's last words for four seconds. The title shows the odds in amber, such as `1v3`, when enemy players in view outnumber you and your teammates in range by two or more. Each row has a dark gradient and a colored left edge. An orange bar shows an active cast or channel. The strip under the health bar shows the enemy's current power in its own color: blue mana, red rage, yellow energy. It follows form changes, so a shapeshifting druid's strip switches with each form. Hidden amounts still draw, because WoW passes them straight to the bar. Enemies without power have no strip.

## Colors

Unselected rows use the contact color for their name, details, number and health strip. The selected row keeps the contact color on its health strip. Enemy players are colored by armor, from squishy to tough: an even gradient from green for cloth (mage, priest, warlock) through yellow-green for leather (rogue, druid) and orange for mail (hunter, shaman) to red for plate (warrior, paladin). WoW hides enemy players' classes from addons, in and out of fights. Every zone uses the same armor colors. The addon uses the readable unit class or a class already observed for the same GUID or full name. In battlegrounds and arenas, where WoW hides every enemy's class, it reads each player's class from the scoreboard, matching by exact name, or by first name when no one else in the match shares it with a different class. The scoreboard is forgotten when you leave. It can also use the class ID or the game’s color curve where WoW allows them. White means that the class is still unknown. The row also displays the hidden class name, such as Warrior or Mage, which WoW lets an addon show without reading it. NPCs use the game's difficulty color for that mob relative to your character. Elite and rare ranks appear as text. These cues don't measure current armor, specialization or time to kill.

## Alerts

When an enemy player comes into view, a banner zooms in near the top of the screen with their name and class in their armor color, accent lines in the same color and a raid-warning sound, then fades out. The dark banner zooms in, shows colored accent lines, then fades. It adds **targeting you** or **off-screen** when WoW reports it. The same player alerts again only after two minutes out of view (adjustable in the options); players already around when you log in, reload or change zones are noted without an alert. When a living enemy player within 30 yards (adjustable) suddenly drops off the radar, the banner says they **vanished**, which usually means stealth. Bounty markers, treasure markers and minimap icons identified as rares or treasures can trigger one banner per marker. `/gewatch rares off` silences rares and treasures. `/gewatch alarm off` mutes all new banners and sounds. In battlegrounds and arenas, player alerts are off by default, since a big fight would alert constantly; turn them on in the options. Bounty, rare and treasure alerts still work there. Alerts never add rows: the list only shows enemies that are there.

**Calls** come on their own, with no setup, and work everywhere. With speech off (the default) each call shows for four seconds as text on the strip above the radar, with a short sound: a raid-warning sound for calls about you, a map ping for the rest. Sounds are at least two seconds apart, and a call made just after a banner's sound stays quiet. In battlegrounds and arenas only calls about you make a sound, unless player alerts are on there. **Voice** is opt-in with `/gewatch speech on` and private: it speaks the same calls instead, with the text. Calls happen only when things get worse; silence means nothing new. Targeting waits for two consistent samples.

- **Warnings** cut in at once, stopping any call in progress: “Ash on you” for one enemy player (by class in battlegrounds where the scoreboard knows it), “3 on you” for several. A count speaks only when it rises, and resets after it falls by two or after three samples with nobody on you. An enemy is named again only after ten seconds off you.
- **Cautions** wait at least seven seconds after the last call, at most three per 30 seconds, and the same words never repeat within 20 seconds; a call that cannot speak within three seconds is dropped. In priority order: “2 on healer” (repeats only when more join), “Ash vanished” (an enemy that had you targeted in the last five seconds), “Ash back” (in the open world, a player whose damage was on one of your deaths, or who was there for two), “1 incoming” (a wave), and “3 on Ash” (team focus, two or more allies).
- Everything else, such as an enemy on a teammate, stays on screen. While the voice is on, alert banners in a fight are silent.

The focus log records each call. `/gewatch alarm off` also mutes the calls; turning off **Alert sound** keeps them as text only; `/gewatch rares off` also quiets the “Rare nearby” call.

A row shows a red **ON YOU** badge and a red left edge when that enemy has you targeted, and **Behind camera** when the client reports it. **→ YOU** on a cast bar means WoW reports that the spell being cast is aimed at you. That is separate from **ON YOU**: an enemy can have your pet selected and still cast at you, or have you selected and cast at someone else. When WoW keeps the answer hidden, the cast bar shows nothing extra. When you die, enemy players who had you targeted are remembered, along with up to three damage contributors the meter identifies as players. These are possible attackers. Their rows show **Death history** in amber with the number of recorded encounters.

**Death recap.** When WoW identifies the killer or reports enemy player involvement, a small card opens beside the radar (or mid-screen when the radar is hidden). It can show the killing blow, damage taken per player, who had you targeted, and how long the fight lasted. It stays while you are a ghost and closes when you are alive again, when the next fight starts, or on a click. Turn it off under **Death recap card** in the options. The probe log notes what the death recap revealed. Entries saved by older versions retain their original counts. `/gewatch grudges` lists them, `/gewatch grudges clear` forgets them, and `/gewatch alarm on` re-enables alerts.

## Reading enemy distance

- **~20–30 yd** means your spell range checks place that enemy between the displayed estimates.
- **≤ 30 yd** or **> 20 yd** means the checks supplied one bound. Enemies beyond your longest spell show as more than that distance.
- **Range unknown** means there are no usable results or the checks disagree.

Range estimates use your learned hostile spells, chosen automatically, so their spacing varies by character; melee reach and unit size can shift the effective edges. WoW Forever does not give addons exact distances or positions for enemies, so there is no direction arrow.

A small arrow beside the range shows the gap changing: pointing down when it closes, up when it opens. It appears only when the enemy moves into a band that lies wholly nearer or wholly farther than the previous one, confirmed by two readings in a row. It stays for about two and a half seconds, then fades over one. It describes the distance between you, which either of you can change: it does not say who moved. A narrower reading inside the old band is not movement, and an enemy that leaves and comes back starts without history.

See [Blizzard's UI Add-On Development Policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534/1) and [the Forever API reference](https://wowaddons.gg/forever-api).

## Nameplate effects (Emanate)

Goblin Eye can make things climb out of enemy health bars, drawn in letters, digits, punctuation and katakana: the damned clawing out of a burning pit on a demon, skulls dropping their jaws on the undead, snarling wolf heads and claw rakes on a wolf, spiders running along the bar on a spider, cogs and pistons on a machine, blades and banners on a humanoid. The look follows the mob: player class first (for enemy players, the class Goblin Eye knows, from the plate, from before the fight or from the battleground scoreboard; if it can't be read yet the plate gets a neutral look and switches once it can), then beast family, then creature type. Everything is born on the health bar, sized to it, and drawn behind the name and the health numbers, which always stay readable. It is cosmetic only and shows nothing Goblin Eye doesn't already know.

It reacts to Goblin Eye's signals, and they stack:

- Your target gets a four-corner reticle that snaps in. When your kick is ready, the reticle flashes.
- An enemy targeting you fires rain at you and its effect flushes red. One on your pet, or loose, throws amber rain off to one side.
- A healer gets green crosses rising; out of mana, they turn grey and thin out.
- Allies focusing the same enemy each add a stream converging on its bar.
- Quest mobs glint gold; rares and bosses glint silver. A mob tapped by someone else drains of colour.
- A nemesis gets an uneven heartbeat throwing crimson rings.
- A cast gathers glyphs into the bar while current runs its outline, coloured by kind: plain, crowd control, heal, lethal, or grey when it can't be interrupted. A cast that lands blasts out of the outline; a kicked cast drops dead and the figures recoil.
- A hit sends chips flying and the figures flinch. Entering combat throws a shock ring and the fire burns faster.
- An enemy closing in brings its figures forward; one backing off sinks them back.
- A moving mob leaves footprints, its figures lean with the motion, and a hard stop throws them forward. What it sheds keeps some of its motion and drifts with the camera. Turning the camera doesn't count as movement, and when you stand still with a single enemy in view its bar moving on screen isn't taken for the mob moving unless the game reports it moving.
- The game won't give a nameplate bar's position on screen (it refuses it in Midnight), so the position is read from Goblin Eye's own frame on the bar, or else the plate. With none readable, the mob's own speed from the game still drives the motion: running and the burst when it stops dead.
- Parts toward you are drawn bigger, sit lower and are solid, covering what's behind them; parts away from you are smaller, higher and glowing. Figures circling the bar keep clear of the bar and the text, and standing stones circle on the ground below it. Farther enemies (Goblin Eye's range band) are drawn smaller.

Settings: Options, AddOns, Goblin Eye has a **Nameplate effects** section. Everything there applies at once, is saved, and matches the slash commands. 100% is the look as designed.

| Setting | Range | What it does |
|---|---|---|
| Nameplate effects | on / off | The whole thing. Off does no per-frame work. |
| Look | auto, mix, or one of the 24 | Which look each mob gets. |
| On which plates | enemies / all | Which nameplates get it. |
| Intensity | Low, Normal, High, Hell | Overall amount (Hell, the default, is everything). |
| Camera zoom | auto, off, x1.5 to x3 | Bigger when the camera is far out. |
| Glow | auto, all glowing, all solid | Auto: the figures, and everything behind the bar, solid; fire, sparks and rain in front glowing. Solid glyphs carry their full colour with a thin dark outline, so they hold against grass, snow or stone; glowing ones add light. |
| Size | 25% to 300% | How big it is drawn and how far it reaches out of the bar. |
| Zoom scaling | 0% to 200% | How much zooming out enlarges it. 0 = the camera makes no difference. |
| Small bar boost | 0 to 200 | A bar narrower than this on screen is drawn as if this wide (90 by default). 0 = off. |
| Density | 25% to 300% | How much of everything. |
| Figures | 0% to 300% | How many figures climb out; above 100% they may crowd closer. |
| Animation speed | 25% to 300% | How fast everything moves and fades. |
| Depth | 0% to 200% | Perspective and parallax. 0 = flat. |
| Camera tilt | 0% to 200% | How much lower things toward you sit, as seen from a camera above. 0 = straight on. |
| Distance scaling | 0% to 200% | How much smaller far enemies are drawn (down to 75% at 40 yards by default). 0 = off. |
| Opacity | 10% to 100% | How solid every glyph is. |
| Brightness | 50% to 200% | Colour strength. |
| Colour saturation | 0% to 200% | 0 = grey, 200% = more vivid. |
| Rain trail length | 25% to 300% | How long trails behind falling glyphs last. |
| Movement reaction | 0% to 300% | Lean, footprints and the burst when a mob stops. |
| Reaction strength | 0% to 300% | How strongly it reacts to targeting, casts, hits and the other signals. |
| Glyphs over name and numbers | 0% to 40% | How visible glyphs are where they cross the text (16% by default). |

The section's Reset button puts every one back.

Commands:

- `/gewatch fx off` turns it off. With it off it does no per-frame work, and Goblin Eye behaves exactly as before. `/gewatch fx on` turns it back on.
- `/gewatch fx test story` shows a stand-in health bar in the middle of the screen running through every signal in a 10-second loop: moving, targeted, targeting you, a lethal cast that lands, hits, kick ready, a crowd-control cast that gets kicked. `/gewatch fx test story <look>` does it with one look, `/gewatch fx test all` cycles the looks, `/gewatch fx test off` ends it.
- `/gewatch fx themes` lists the 24 looks; `/gewatch fx theme <look>` uses one for every enemy, `auto` (default) picks by mob, `mix` varies it per enemy.
- `/gewatch fx intensity 1-4` sets how much there is (4, the default, is everything). `/gewatch fx size 25%-300%` sets how big it is and how far it reaches out of the bar. `/gewatch fx who enemies|all` picks which plates get it.
- `/gewatch fx set <setting> <value>` sets any slider above, for example `set density 150%` or `set figures 0`; `/gewatch fx params` lists them all with their ranges and current values. `/gewatch fx glow auto|on|off` sets the glow.
- `/gewatch fx zoom auto|off|1-3`: with `auto` (the default) everything is drawn a little bigger the further out the camera is (about 1.36 times at the farthest zoom, never more than 1.5 times at 100% Zoom scaling), read every frame so it keeps in step with the plate while you zoom. A number sets the factor yourself; `off` sizes it to the bar alone. Either way a bar that's small on screen is drawn as if it were a readable size.
- `/gewatch fx stats` shows the frame cost. `/gewatch fx probe` checks the game features it relies on on your current target; paste its output when reporting a problem.
- `/gewatch fx reset` restores the defaults, sliders included.
- `/gewatch fx probes` checks everything about your client that the effects rely on, at once, and opens a box with the results to copy (Ctrl+C, Escape to close). The results are also saved in `GoblinEyeTargetWatchDB.emanate.probes`. `/gewatch fx probes watch` records 20 seconds of you and your target moving, for the steps below; run `/gewatch fx probes` afterwards to see it with the rest.

Probe steps (target an enemy first, ideally one standing alone):

1. `/gewatch fx probes watch`, then stand still for 5 seconds, strafe left and stop, strafe right and stop.
2. Turn with the keyboard, then turn by holding the right mouse button.
3. Zoom the camera all the way out and back in.
4. `/gewatch fx probes` and copy the box.
5. Repeat 1 to 4 once inside a battleground, with an enemy player targeted.

The effect frames are Goblin Eye's own, anchored to the health bar in the background; Blizzard's nameplates are never modified. Creature types and families are read by their English names, so on other clients mobs fall back to the neutral look until those names are added. Settings are saved per character in `GoblinEyeTargetWatchDB.emanate`. The glyph atlases (`glyphs.tga`, and `glyphs_solid.tga` derived from it by `tools/build_solid_atlas.py`) are made from Noto Sans Mono CJK (SIL Open Font License; notice in `Emanate/licenses`). The figures are original. Tests: `lua5.1 tests/test_core.lua`, `lua5.1 tests/smoke_wow.lua GoblinEyeTargetWatch`, `lua5.1 tests/check_toc.lua`.
