# Goblin Eye Enemy Radar: Changelog

## 0.80.3

- Fixed: with speech on, a callout WoW would not speak (no text-to-speech voice) went missing, with no text and no sound. It now sounds and shows on the alert strip, as it does with speech off.
- New **call log**: every callout is saved with how it went out: spoken, chimed, or shown only and why (for example, "battleground player alerts off"). `GoblinEyeTargetWatchDB.callLog` keeps the last 100. `/gewatch calls` prints the last eight.
- When WoW reports that it played a spoken line, or failed to, the report is added to that line in the log and counted in the gate log (`tts_playback`).
- New `/gewatch voice`: says a test line and prints whether speech is on, the voice, WoW's text-to-speech volume and rate, and whether WoW played it.
- Raid frame cells are easier to read on the see-through background:
  - A live enemy's health fill is over half solid (52% at the default opacity, up from 29%).
  - A held slot (an enemy out of range, tagged HOLDING) is now hollow, with no fill, and still faded to 46%. Before, held and live cells looked too alike on the see-through background.
  - The color for who an enemy is on (blue tank, yellow healer, purple pet, red you) is stronger and reaches across the whole cell, and its left edge is wider.
  - The gold line round each cell is stronger.

## 0.80.2

- Fixed: the watch strip's target line began with a stray `|ff9eed93` before TARGET. A color code was missing its `c`, so WoW printed it as text instead of coloring the word green. A new check, `tests/check_color_codes.lua`, catches any color code missing its `c`.

## 0.80.1

- **Goblin Tech** is now the default look. A look picked under Options → Window → Look, or with `/gewatch look`, is kept as before.

## 0.80.0

- New option, **Look**, with four choices: **Noir & Gold** (the default, unchanged), **Night Glass**, **Goblin Tech** and **Ghost**. Pick one under Options → Window → Look, or type `/gewatch look noir|glass|tech|ghost`. It applies at once, in combat too: the radar, its strips, the heal and tank buttons, the alert banner, the death recap and the debuff hover list all change color and lettering.
  - **Night Glass**: cool smoked glass, steel hairlines and an ice-blue accent, no corner ticks, in Barlow and Barlow Condensed.
  - **Goblin Tech**: phosphor green on black, with amber for your target and corner brackets. Labels in Rajdhani, numbers in JetBrains Mono, a terminal's monospace.
  - **Ghost**: little but light text over the world. Faint warm lines, no corner ticks, in Manrope.
- Every look keeps red for death and for an enemy on you, and the Background opacity setting applies to all of them. Each look's text was measured against Noir & Gold's and sized to fit the same cells. Goblin Tech's monospace runs a quarter wider, so it is kept to numbers and lines; names use the narrower Rajdhani.
- New font files ship in `Media/Fonts`, under the SIL Open Font License: Barlow, Barlow Condensed, Rajdhani, JetBrains Mono and Manrope, cut down to Latin letters. Barlow, Rajdhani and Manrope lacked the → and ◆ the addon shows; those two come from JetBrains Mono. **Restart WoW after installing this version**: WoW finds new files only after a restart, and until then the new looks use WoW's own fonts.
- The gate log records which look loaded and whether its fonts did.

## 0.79.2

- The radar is see-through. Its background was nearly solid and hid the world behind it. Now the big panel behind it is only a faint tint under its gold lines, and the cells and their health fills are light enough to see through. Text, gold lines and bars stay solid.
- New option, **Background opacity** (0 to 100%, default 20%), or `/gewatch opacity <0-100>`. At 0% only the gold lines, health fills and text show; 100% is solid, as before. It applies at once, in combat too. The strips above the title are a little more solid than the cells, so their alerts stay readable.

## 0.79.1

- Fixed: in 0.79.0 the in-combat hover list of your debuffs failed to build. It still asked for a font that 0.79.0 had replaced. It now uses the new font, on the same warm black.
- The death recap now names the killing blow from WoW's damage meter. WoW Forever's own death recap gave no events at any death, but the meter gives each spell's overkill, and only the hit that kills you has any. The card shows who landed it, the spell and the overkill. When two spells show overkill and only one is marked deadly, that one counts; otherwise the card makes no guess. A killer who is a player is marked as a nemesis and goes on your grudge list, as with WoW's recap.
- The probe log's meter line now counts the spells with overkill and those the meter marks deadly, and names the blow it found. The gate log records whether the Noir & Gold fonts loaded.

## 0.79.0

- A new look, Noir & Gold: warm black panels with thin gold rules and gold corner ticks, titles and tags in Cinzel, names and numbers in Spectral. Deep red is kept for death and for an enemy on you. Both fonts ship with the addon, cut down to Latin letters, under the SIL Open Font License (`Media/Fonts`). WoW finds new files only after a restart, so restart the game once after updating; until then the addon uses WoW's own fonts.
- The radar is one gold-ruled panel behind the header and the enemies in view, with a soft shadow, and it grows and shrinks with them. The title is gold, and the count line under it is in italics.
- Raid frames have a gold hairline round each cell, health fills shaded like glass, who-it's-on in italics, and outlined gold tags. An enemy on you gets a red YOU chip and a red rule inside the cell, with a red glow that slowly breathes. Your target gets a pale gold double rule. Casts keep their colors by kind on a dark bar with a gold edge, in italics, and the KICK chip is gold and gently pulses.
- H1, H2, Tank target and Last target are gold-ruled plates. The on-you, off-list and focus strips above the title use the same colors and fonts.
- The death recap card is redesigned. It names who did it in large type, with one line on how: the killing blow when WoW's recap has it, otherwise their share of the damage you took. A gold bar under it shows every source's share. Hover and the card opens in place to the whole fight instead of showing a tooltip: every source with its share and spells, the last hits when WoW's recap has them, who had you in their sights, and who goes on your grudge list. The card fades in as it rises into place.
- The enemy arrival banner uses the same fonts and a warm black band.
- Includes 0.78.3's death recap probes.

## 0.78.3

- In 0.78.2 the death recap's hover never showed a killing blow or last hits: WoW Forever's own death recap answered "no events" at every death. The probe log now records what it answered: how many recap IDs said no, were hidden or failed, and the first error. The gate log records which recap functions the game offers.
- The probe log now lists the fields of a damage meter spell entry, and the meter line counts how many spells were named. These show whether the hover's per-attacker spell lines can work.

## 0.78.2

- Raid frames are shorter: 52px tall instead of 72px, at the same width, with no line kept empty. Each cell has three lines: number, name and health; who it's on and range; then your debuffs with one tag at the right end. At 3 columns, 40 enemies now take about 750px of height instead of 1030px.
- A cast now covers the who-it's-on and range line while it lasts, instead of having a line of its own. The color wash and edge still show who the enemy is on, and the KICK chip still shows when it's in range.
- A tag no longer hides while its enemy casts. Debuff icons use the room left of the tag: five beside a short tag such as HEALER, all eight without one. Hover still lists every debuff and tag.
- The death recap card no longer cuts off long lines. Each line wraps to up to three lines, and the card grows to fit.
- Hover over the death recap card for the full details: the killing blow with overkill and critical, the last ten hits from WoW's death recap with the time before death and your health after each, every damage source (not only the top three) with its share and spells, and everyone who had you targeted. Values the game keeps hidden are left out or show as `?`.

## 0.78.1

- Raid-frame debuff timers are now visual instead of numeric. A dark sweep turns clockwise over each icon for as long as the debuff lasts, like Blizzard's own debuff icons, and a refresh restarts it. The countdown numbers are gone, even with WoW's cooldown-number option on.
- Without the numbers, the icons are bigger: 16px instead of 12px. All eight still fit, in one line centered under the cast bar. The raid frames are the same size.
- Hover still lists each debuff with its exact time left.

## 0.78.0

- Added an optional watch strip for pin, focus and target, including confirmed gap changes, public speed readings, observed ally counts and a short lost-pin indicator.
- Added live row coverage and a filtered spoken summary with bounded distances. Hidden panels no longer report an old roster.
- Added quiet nameplate effects and a six-round practice dummy with a dedicated key binding and reaction-time scoring.
- Separated selection from spell destination, removed damage attribution from burst alerts and gated interrupt cues on confirmed data. A timer without readable readiness now uses CD?.
- Stopped substituting an arbitrary plate in target movement recordings. Added checks for recycled pins and cleared stale team data on hide.

## 0.77.6

- The Raid frames layout now defaults to 3 columns instead of 4. Four columns made the window too wide while 3 keeps it compact without stretching as far downward as 2. Saved column choices are kept; change anytime under **Raid frame columns** or `/gewatch columns <2-5>`.

## 0.77.5

- The Raid frames layout now defaults to 4 columns instead of 2. With room for the debuff timers, the cells are taller, and 2 columns ran too far down the screen. If you chose a column count yourself, it is kept. Change it under **Raid frame columns** in the options or with `/gewatch columns <2-5>`.

## 0.77.4

- Enemy raid frames now show up to eight of your debuffs, up from five, in the same space. Icons sit in two lines of four, each with its countdown to the right. The raid frames are the same size as in 0.77.3. Hover still lists every debuff.

## 0.77.3

- Raid-frame debuff icons stay bound to their enemy's nameplate when you change targets. A target or focus change also requests a fresh aura list, including when WoW reuses the same unit token for a different enemy.
- Saved timer diagnostics now record target changes, the selected frame's native unit binding when known, and whether the last recorded spell rank is in the native display filter.

## 0.77.2

- When direct aura reads yield no icons, enemy raid frames can now use WoW's managed aura display for personal class debuffs. The game binds the icon and countdown to the affected enemy. The fallback covers selected character spells and their learned ranks.
- The saved diagnostic log now records aura lookup failures, display mode, widget initialization errors, and the last readable player cast. The timers status command reports how many frames use the managed display.

## 0.77.1

- A confirmed personal debuff now keeps its icon when WoW hides its expiration time. A native duration object can drive the countdown. The radar also checks indexed auras, recent spell names and IDs, and the selected target when its matching nameplate has no readable effects.
- Fixed a combat error that interrupted radar updates when WoW hid whether an enemy cast could be interrupted.
- Added `/gewatch timers` to report visible frames, personal debuff icons, and unavailable aura lists.

## 0.77.0

- Enemy raid frames now show icons and countdowns for your five soonest-expiring debuffs. Hover over a frame for the full list with spell names and remaining times.
- Timers cover all classes and spell ranks and require a readable expiration time and a caster matching your character. Refreshing a spell updates its timer, and removing it clears the icon.

## 0.76.0 (changes since 0.75.0)

### Added
- **Raid frames layout**, now the default. Enemies show as compact cells, filled with health in the enemy's color: armor for players, difficulty for NPCs. Each cell shows its number (the same one above the nameplate), name, health percent, who the enemy is targeting, range, and the cast bar with the KICK chip, or one tag when it isn't casting.
- Up to **40 enemies** in the Raid frames layout, enough for the biggest battlegrounds. The List layout holds 14, as before.
- Options: **Layout** (Raid frames or List) and **Raid frame columns** (2–5). 4 or 5 columns keep all 40 on screen. Both apply outside combat.
- Commands: `/gewatch layout grid|list` (`/gewatch layout` alone switches between them) and `/gewatch columns <2-5>`.
- In the Raid frames layout:
  - A red ring and **YOU** mark an enemy targeting you. Your target gets a gold border.
  - A cell fades while its enemy is beyond the range of all your spells, unless it's your target or on you.
  - Each cell's tooltip lists every tag.
  - Same-named packs show the count first (`3× Defias Pillager`), with no card around them.
  - Unknown range shows as `?? yd`.
  - The header is narrower: "Previous target" reads "Last target", and the H1/H2 and tank buttons are smaller.

### Changed
- Nameplate effects are now **off by default**. This update turns them off once on every character. Turn them back on with `/gewatch fx on` or under **Nameplate effects** in the options, and that choice is kept.
- The nameplate effects Reset restores the look without turning the effects off.

### Fixed
- The README said the window had 20 visible positions; it had 14.
