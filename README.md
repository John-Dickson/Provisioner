# Provisioner

A World of Warcraft addon that adds a **Provisions** tab to the auction house. It lists the
food, drink, potions, elixirs, flasks and scrolls you can use, sorted or grouped by the stat
they give, and buys them for you.

Written for the WoW Forever client (interface 16001).

## Features

- **Provisions tab**: one scan finds every consumable on the auction house, including the
  ones Forever files under Trade Goods (Lesser Mana Oil, Lesser Wizard Oil). Filter it by
  type, stat, role (Melee, Ranged, Spell damage, Healer, Tank), Usable now, Well Fed only
  and a price cap. Mana and rage items show for classes that use them, whatever the role.
- **Best value**: for each stat, keeps the biggest bonus within your price cap. It keeps one
  item of each kind (food, elixir, flask, scroll, potion), because their buffs stack.
- **Temporary weapon enhancements**: sharpening stones, weightstones, wizard oils and mana
  oils are grouped together in one section, just above resistance.
- **Melee procs**: items that sometimes deal extra damage when you hit in melee
  (Dragonbreath Chili, Shadow Oil, Frost Oil) have their own stat, shown for the Melee and
  Tank roles.
- **Buying**: items sold as one pooled stock (potions, food) are bought in one go at a
  quoted price. Items sold as separate listings (oils) are bought one listing per click,
  cheapest first, with the price shown before each click and never more than the quantity
  you typed.
- **Favourites**: star items to pin them to the top of their section, or show only your
  favourites.
- **Keep in stock**: set how many of an item to hold, as a default or per item. Pick the
  default from the menu or type your own amount.
  **Restock** then buys favourites up to that amount, one item at a time, showing the price
  before you buy.
- **Missing buffs bar**: a set of buttons, usable anywhere, for the buff items in your bags
  whose buff isn't active. Its order follows your role, which is set from your talents.

## Installation

1. Download `Provisioner-<version>.zip` from the
   [latest release](https://github.com/John-Dickson/Provisioner/releases/latest).
2. Unzip it into `World of Warcraft/_forever_/Interface/AddOns/`, so you get
   `AddOns/Provisioner/Provisioner.toc`.
3. Restart the game or type `/reload`.

Don't use GitHub's green **Code → Download ZIP** button: it names the folder
`Provisioner-main`, and the game won't load it under that name.

## Commands

| Command | What it does |
| --- | --- |
| `/prov bar` | Show or hide the Missing buffs bar |
| `/prov why <item>` | Say why an item is or isn't on the bar |
| `/prov autoscan` | Turn scanning when the tab opens on or off |
| `/prov reread` | Read every item's effects again |
| `/prov unhide` | Show every item you hid on this character |
| `/prov keep <number>` | How many of an item to hold; buying fills up to it (0 = off) |

## Libraries

- [LibStub](https://www.wowace.com/projects/libstub) (public domain)
- LibAHTab by plusmouse (MIT, see `Libs/LibAHTab/LICENSE`)

## License

MIT. See [LICENSE](LICENSE).
