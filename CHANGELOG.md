# Patch notes – Destroza Crafts

## v1.11.6
- Addon icon without the round frame (only the symbol).

## v1.11.5
- New green addon icon (minimap button and AddOn list).

## v1.11.4
- Performance: Transmutes only listens to your own spell casts, not to every player's (noticeable in battlegrounds and raids).

## v1.11.3
- Fixed: after a while the list showed "item 12345" with a red question mark instead of names and icons. The game drops item data from its cache; items are now simply loaded again instead of being given up for the rest of the session. Icons show at once while names load.

## v1.11.2
- Warning chips moved up to the status line (next to the scan age), where they have room; the search bar now uses the freed space.

## v1.11.1
- Warning chips above the list: when they don't fit next to the search bar, a single chip ends in "..." and several chips show only their "!" - hover for the full text.

## v1.10.0
- Professions: with "Show all professions" on, clicking a single profession now switches to showing only that one.
- Professions: every profession switch has its icon.
- Switches in the pill style of EllesmereUI.
- Options that have no effect right now are greyed out and their tooltip says why (e.g. "Count all my characters", "Buy reagents on the AH", "AH sale: min listings").
- Tooltips added for options that had none.
- AH scan age is shown as a coloured badge: green under 1 h, yellow up to the warning age, red after it.
- Crafts checked live get a small blue tick in front of their numbers.
- Empty list: clearer hints (no AH scan yet, search, Naowh not loaded) and a "Reset filters" button when the filters hide everything.

## v1.8.1 - v1.9.6
- Changes between these versions were made locally and are not listed here (Broker, Writs, Transmutes and Vendor Crafts improvements).

## v1.8.0
- Renamed: **Destroza_VendorCrafts** is now **Destroza_Crafts** – the addon has long done more than vendor crafts.
- First version on GitHub (install and update via WowUp).

## v1.7.1
- **Warning for suspiciously cheap AH prices:** If the cheapest listing of a reagent is below 60 % of Naowh's median price, the row gets an orange **?**. The tooltip shows the cheapest price, the median and the profit at median price; the recommendation says **CHECK LIVE FIRST**. After *Check live* the warning disappears.
- Fixed: The box at the Auction House showed "bags full: 0 crafts".

## v1.7.0
- New column **Bags full**: profit for full bags (e.g. "307x 2g 1s"), sortable.
- Removed the **Gold/h** column (it ignored AH quantity and bag space).
- "Profit" is now called **Profit per craft**.
- The sorted column has a real arrow and a colored background.

## v1.6.0
- At the Auction House: a **Vendor Crafts live** button below Naowh's *Scan Prices* with the current best deal and a Queue button – without opening the big window.

## v1.5.3
- Settings open to the left via the arrow + gear icon left of the title; everything else stays in place.
- *Check live* shows animated dots and a pulsing border while scanning.

## v1.5.2
- *Check live* and *Refresh* are bigger and sit in the *Best for you now* row.
- The sidebar is collapsible (collapsed by default), making the window narrower.
- Removed the *Show crafter column* option – the column is always shown.

## v1.5.1
- Removed the *Min AH listings per reagent* filter; the live check now uses 90 % of the listed quantity instead.
