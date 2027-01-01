# Changelog

## v1.67.3
- Fixed (Auction Watch): after every post or cancel it read your auctions and searched each of your listed items even while it was switched off. The auction house answers one request at a time, so the Post button stayed grey meanwhile. Switched off, it now sends no requests at all.

## v1.67.2
- Raid Prep mini view: the list stays on the character you opened it on. Before, logging onto another character to mail things over switched the list to that character, and you had to pick your main under "For:" again. On the other character, Attach and "Pick up from" now work for your main right away.
- Closing the mini view with x forgets the character; next time it starts on the one you are on. You can still pick any character under "For:".

## v1.67.1
- Skill-Up: fixed "No route found" for Enchanting from skill 1. The recipes every enchanter starts with (Runed Copper Rod, Mote of Magic, Novice's Practice Wand, the first bracer enchant) were treated as if they needed skill 10 or 20.
- Skill-Up: recipes you already know always count as craftable, whatever skill the data gives.
- Skill-Up: item data that arrives after Plan Route is used now. Before, "loading ... items" stayed and those results counted as worth nothing.

## v1.67.0
- Ready icons: every character counts now, on both linked accounts and on all your servers (PvE and PvP). An icon stays until you click it away or use the cooldown. The tooltip says when a character is on the other account or another server.
- "Also this account" is on by default. Naowh's own profession cooldown reminders show those characters too, so turn one of them off if you see them twice.
- Fix: characters of a linked account on a server with another ID were hidden everywhere (no ready icon, not in the Characters column) and not contacted at login.
- With several transmutes known, the cooldown that runs longest counts.

## v1.66.1
- Transmutes: new button "Test ready icons" under Other account. It shows an example Transmute and Mooncloth icon for 20 seconds, so you can see what the reminder looks like and drag it where you want it. Real cooldowns are not touched.

## v1.66.0
- Transmutes: cooldowns across WoW accounts. Link your other account once (Transmutes > settings > Link another account, both online on the same server and faction, accept the popup there). From then on both accounts tell each other their Transmute, Mooncloth and Salt Shaker cooldowns whenever both are online.
- The other account's characters show up in the Characters column (marked *) and in the row tooltip. The countdown keeps running while the other account is offline. A cooldown it starts while you are offline arrives the next time both are online.
- New: an icon on your screen when Transmute or Mooncloth is ready on the other account, with the character's name below. Click it away, right-click for a menu, drag to move; hidden in combat. Option "Also this account" for the characters of this account (off by default).
- Both accounts need this version.

## v1.65.2
- Writs: "Up to a standing" works before you have earned any reputation with the supply faction. If it isn't in your reputation list yet, planning starts at Neutral 0 instead of stopping with "no supply faction standing found".
- Writs: your standing is also found when its header in the reputation list is collapsed (once the addon has seen the faction). Before that, the status line tells you to open the collapsed headers.

## v1.65.1
- Profit Crafts: Target Dummies that pay most when you place and loot them are easy to spot now. The row is tinted green and says PLACE & LOOT behind the name, with the Fused Wiring chance used (orange ~ = estimate, green = your own dummies); the Fused Wiring icon replaces the small TD before the profit. "Best for you now" and the auction house top 3 show the badge too.
- The row tooltip says what to do with the dummy and shows your own Fused Wiring count so far, also before the 50 dummies are full.

## v1.65.0
- Legacy talents are read from the character you are on: Master Chef, Bartering, Working Overtime, Diplomat and Frequent Flier. The ranks follow a respec and a character switch by themselves; the sliders show them greyed out.
- New button above the Legacy sliders (Profit Crafts, Skill-Up Crafts and Writs): "Automatic: this character" or "Set by hand". By hand, your slider values count as before, on all characters. They are kept while Automatic is on.
- If the game doesn't answer for a talent, its slider counts and stays editable.
- Profit Crafts: Master Chef and Bartering moved to their own "Legacy talents" section under Advanced.

## v1.64.1
- Raid Prep, its mini view and the "on twinks / mail" hint on Transmutes only count characters of the server and faction you are on - nothing can be mailed or fetched across servers. A character picked in the mini view on one server is ignored on the other and is back when you return.

## v1.64.0
- Portfolio: one server (and faction) at a time. Characters, gold, purchases and sales, prices, value history, held times and favorite prices of e.g. your PvE and PvP characters no longer mix.
- Portfolio: new server dropdown at the top (shown when you have characters on more than one server). It always starts with the server you are on; pick another one to look at it with the prices of your last scan there. After a character switch it is back on the current server.
- Your value history so far goes to the server with most of your characters; points that were taken on another server are left out.
- Fix: "Count all my characters" and the Crafter column mixed characters of all servers of a faction, because Forever gives addons no realm name. Characters are now told apart by their server number.

## v1.63.0
- Profit Crafts: Target Dummies (basic, Advanced, Masterwork) as a way to earn gold. New switch "Loot Target Dummies" (on): a dummy counts with what looting it gives on average - Fused Wiring at its AH price after the 5% cut. Rows that pay most this way show a green TD before the profit.
- The Fused Wiring chance starts as an estimate (15% / 25% / 35%), because Wowhead has no reliable Forever numbers yet. The addon counts your own dummies (all characters of the account); after 50 of a kind it uses your real loot instead, other parts included. The row tooltip shows the chance used, your progress and the chance needed to break even. Click a dummy's row to reset its count.
- Dummies are planned with their 2 min cooldown: "Profit in X min" and "Bags full" never count more than you can place in your crafting time.

## v1.62.1
- Portfolio: the favorite alarm (chat message and raid warning sound when a favorite's price moved since the last AH scan) is now off by default, also for existing setups and profiles. To use it, turn on "Chat message after each AH scan" in the Portfolio sidebar under "Favorite alarm"; the sound has its own switch and is off by default too. The Auction Watch alarm is unchanged.

## v1.62.0
- Raid Prep: new category "Keys & Charms" (Combat column) for things you carry but don't use up - Drakefire Amulet (Onyxia's Lair), Brooch of the Wardens (Vord'anaar Prison in Barrow Deeps) and Cache of Mau'ari. The Cache is packed by itself as soon as any Juju is on your list (and leaves again with the last Juju unless you added it yourself).

## v1.61.2
- Raid Prep: the "+ Add" item list is longer - 24 items at a time instead of 14 (it still scrolls with the mouse wheel).

## v1.61.1
- Raid Prep: Field Repair Bot 74A can be added to the packing list (category Engineering).

## v1.61.0
- Raid Prep mini view: Attach (mail) and Withdraw (bank) no longer split stacks. They move the best whole stack instead - one of exactly the amount, else the smallest that covers it, else the biggest ones until it is covered. Sometimes a few more than needed, but much faster, no free bag slot needed and no more hiccups from stacks still settling after a split.

## v1.60.0
- Auction Watch: likely sales of others are no longer printed to chat. Each item has a small "SOLD 24H" button (left of MIN) with the count of the last 24 hours; hover shows every likely sale with time (and date if not today), how many, the seller and the price each, plus the counts of the last hour and the last 24 hours. Right-click clears the item's list. Kept for 24 hours (up to 40 per item), also across logouts - easy to check after being AFK.

## v1.59.0
- Auction Watch: likely sales of others. An auction of someone else that was among the cheapest at the last refresh and is gone at the next one - while it was not about to run out - was most likely bought (a cancel looks the same, hence "likely"; a seller who takes his auction back and posts it again at the same price is not counted). Each one prints a chat line ("Likely sold: item for price (seller)"), and every watched item shows "~N sold / 1h" in light blue.

## v1.58.3
- Writs: "Start route" stands out now - bigger, filled in the accent colour with an accent border (stronger on hover), greyed out while there is no plan.
- Writs: the help text no longer says "once a day" - each writ can be handed in once.

## v1.58.2
- Auction Watch: the sale sound sometimes played twice - once for the AH's "sold" notice and again when the next refresh found the auction sold in your list (more than 3 s later). A sale already announced no longer sounds again from the list; the list only sounds for sales no notice came for.

## v1.58.1
- Writs, Merchant's Favor: the crate list stayed empty ("No Waylaid Crates known yet") when the crate names were still loading the first time it was built. It is built again once they are loaded, also when the Writs tab is opened later.
- Merchant's Favor: "Earthly Expert Herbs" and "Flowering Expert Herbs" crates were missing from the list.

## v1.58.0
- Window buttons in Windows style, drawn as icons: X closes (red on hover), one square = Maximize (mini views: Skill-Up Tracker, Raid Prep mini view), two squares = Restore Down (big window: opens the mini view of the Skill-Up or Raid Prep tab and closes the window; only on tabs that have one).

## v1.57.2
- Auction Watch: the sale sound never played - it only listened for the chat line "A buyer has been found ...", which Forever doesn't seem to send. It now also reacts to the auction house's own sale notice and to an auction of yours turning "sold" in your auctions list (as Naowh notes sales). One sound per sale.

## v1.57.1
- Auction Watch: the fee counter took AH purchases (and other money spent at the same moment) for deposits - e.g. 881g lost after 24 cancels. A deposit now only counts up to 5% of the item's price, and a cancel takes no money change any more. The wrong values learned so far and today's fee sum are reset once.

## v1.57.0
- Auction Watch: tidier window. It shows your items, Cancel old and the fee line; the settings fold out under a "Settings" button at the top, in three columns: Refresh (refresh time), Posting (Counter duration, Cancel older at same price) and Alarm (Sound, Flash, Sale sound, Repeat with its time). "Sale coin" is called "Sale sound" now.

## v1.56.0
- Auction Watch: "Repeat alarm" (off by default) with a slider "Repeat every" (5-120 s, 15 s). While you are not on top and Counter is possible, sound and flash come again at that pace until you are on top again.

## v1.55.2
- Auction Watch: the Cash register sale sound is gone (the three coins didn't play). Default is Quest complete.

## v1.55.1
- Auction Watch: pick the sale sound - right-click Sale coin: Cash register (3 coins, new default), Quest complete, Ready check, Level up or the single coin. A click in the list plays it.

## v1.55.0
- Auction Watch: right-click Sound, Flash or Sale coin to test it (named in their tooltips). The Test alarm button is gone.

## v1.54.10
- Auction Watch: "Also older at same price" was cut off.

## v1.54.9
- Auction Watch: new switch "Sale coin" (on) - a gold coin sound when one of your auctions sells, for any item and also with the auction house closed. The window is a bit wider for it.

## v1.54.8
- Auction Watch: the fee counter stayed at 0. The deposit is now read from your money when an auction is created - for every post, also Naowh's - and counted as lost when that auction is cancelled. Auctions posted before this version have no deposit on record; they count with the last deposit seen for the same item.

## v1.54.7
- Auction Watch: a click on an item opens the auction house's list of all its auctions (Back / Bid / Buyout), not Naowh's Buy page. Only when Naowh's window covers the AH does its own listing of the item open.

## v1.54.6
- Auction Watch: the alarm sound is back on the Master channel.

## v1.54.5
- Auction Watch: the alarm sound plays on the Sound Effects channel (was Master).

## v1.54.4
- Auction Watch: click an item row to open its auction page (Naowh's Buy page with its listings, as from Naowh's My Auctions); Shift-click links it in chat.

## v1.54.3
- Auction Watch: Test alarm fires at once (no 3 s wait).
- Auction Watch: the window is wider - the fee line, "Refresh every" and "Sound" were cut off.

## v1.54.2
- Auction Watch: Cancel old shows red while there is something to cancel.
- Auction Watch: Cancel old goes strictly oldest first (undercut and older duplicates alike); the tooltip said "undercut first", that was wrong.

## v1.54.1
- Auction Watch: the refresh time is a slider now (3-120 s, click the number to type one) instead of 15/30/60 s.
- Auction Watch: "Test alarm" button - shows the warning text, plays the sound and flashes the taskbar after 3 s (switch to another window to see the flash).

## v1.54.0
- New: **Auction Watch** at the auction house (switch "Auction Watch" next to "Top 3 crafts" under Naowh's Scan Prices, or /dcah).
  - Every 15/30/60 s it reads your auctions and their listings. Each item shows whether your auction is the newest at the lowest price ("On top") or who is newer.
  - Alarm when someone else takes the top: raid warning text, sound and a taskbar flash (sound and flash can be switched off).
  - Counter: posts one more from your bags at exactly the lowest price - matched, never lower. One click = one post (the game needs a click or key press for every post). Locked for 3 s after a post against double clicks.
  - Minimum price per item: below it Counter stays off and the alarm says so.
  - Cancel old (N): each click cancels one undercut auction, then (switch on) your older auctions at the lowest price; the newest stays.
  - Fee counter: counters, cancels and the deposits lost by cancelling today.
  - Key bindings (Esc > Key Bindings > AddOns > Destroza Crafts): "Auction Watch: Counter" and "Auction Watch: Cancel next old auction".
  - Right-click an item row to stop watching it. Commodities are not watched (no order by time).

## v1.53.0
- Raid Prep mini view: "For:" shows your character's name (first name and surname, class colour) instead of "This character".
- New **Pick up from** list under the packing list: the characters you still have to log onto for what is missing after your bags, your bank (Withdraw) and, for a twink, what you carry (Attach). Sorted for the fewest logins: the character that covers the most comes first, characters that add nothing new are left out. Hover a character to see which items and how many to take.

## v1.52.0
- Raid Prep mini view: Withdraw now works for "This character" too. At your open bank it takes what your own list is still missing from your bank into your bags (stacks split to the right amount). Rows show the gold bank icon with the amount on your bank for your own list as well.

## v1.51.5
- Fixed: Attach put the whole stack into the mail when only part of it was needed. A bigger stack is now split into a free bag slot first, then the exact amount is attached.

## v1.51.4
- Raid Prep mini view: with bank and mailbox open at once, Withdraw sits left of Attach instead of on top of it; the window is a bit wider for that.

## v1.51.3
- Raid Prep mini view: the right-click menu says what it does ("Add missing (N) to Shopping List" ...).
- Menus: an option's tooltip shows beside the menu instead of behind it.

## v1.51.2
- Raid Prep mini view: the twink picked under "For:" now stays on every character you log onto, until you close the mini view with x - gather its consumables from all your bank characters. On the twink itself the mini view shows its own list.
- Attach always writes the twink's name into To (before, only when To was empty).

## v1.51.1
- Raid Prep mini view: Attach now shows as soon as a mailbox is open (it only showed when the Send Mail tab was open at the last update) and switches to Send Mail itself. Withdraw and Attach know the bank and mailbox state even when the mini view opens later.
- The mini view is wider, so "Hide packed" no longer covers Withdraw/Attach.

## v1.51.0
- Raid Prep mini view, list for a twink: a gold bank icon with a number shows how many it still needs are on your bank (after what you carry).
- At your open bank, **Withdraw (N)** takes those amounts into your bags (stacks split to the right size) - then Attach at the mailbox.

## v1.50.0
- Raid Prep mini view, list for a twink: a mail icon with a number shows how many of an item you carry that the twink still needs (soulbound items left out).
- At an open Send Mail tab, **Attach (N)** puts those amounts into the mail - stacks are split to the right size - and fills in the twink's name if the To box is empty. Sending stays up to you.

## v1.49.1
- Raid Prep mini view: right-click an item to put it on Naowh's Shopping List - what is missing, what is missing minus what your account holds, or the planned amount. Blasted Lands buffs and Jujus put their hand-in mats on the list.

## v1.49.0
- Raid Prep mini view: **"For:"** picks whose packing list it shows - this character or one of your twinks. For a twink it uses the preset picked on that character and counts its bags, its mailbox and the mail you send it right now, so you see what is still missing while you mail consumables over.
  - Mail you send counts at once until the twink opens its mailbox (Syndicator tracks that itself; with EllesmereUI or Naowh as the source Raid Prep keeps it).
  - "Shopping List" then buys for the twink.
  - The choice is kept per character. The mini view stays open on every character until you close it with x.

## v1.48.4
- Raid Prep tooltips: when another addon already lists the item on your characters (Baganator/Syndicator, EllesmereUI's tooltip counts, Naowh's Alt Item Counts), Raid Prep adds no account lines of its own.

## v1.48.3
- Fixed: the Raid Prep mini view did not update when items moved into or out of your bags (from the bank, mail, looting, using them).

## v1.48.2
- Fixed: the Skill-Up Tracker opened on every character once it was open on one - on a twink without that profession it planned a route from skill 0. Whether the Tracker is open is now saved per character.
- Skill-Up: the planned profession and a manual start skill are saved per character too. Each character starts with its own profession; your main keeps its current choice.

## v1.48.1
- Account stock (Portfolio, Raid Prep, Transmutes): Naowh QoL's **Alt Item Counts** is now a source too, after Syndicator and EllesmereUI Bags. With only Naowh installed you get every character's bags, bank and mail (as Naowh last saw them) - turn on Alt Item Counts in Naowh QoL.
- Raid Prep tooltips: with Naowh's Alt Item Counts on, only the account sum is added - Naowh lists the characters in the item tooltip already.

## v1.48.0
- Raid Prep: new **mini view** ("Mini view" top right on the tab, or a key binding). A small window with the active preset (name in the title): every planned item with in bags / planned (green packed, yellow = hand-in mats cover it, red missing) and +N = what your other characters, banks and mail hold on top (blue when that would be enough - fetch it).
  - Switch "Hide packed" shows only what is still missing; the footer shows Packed x/y and what is still to buy.
  - "Shopping List" puts what is missing on Naowh's Shopping List. What your account holds elsewhere is not bought again; Blasted Lands buffs and Jujus put their hand-in mats on the list.
  - Opening it closes the big window; [ ] opens the Raid Prep tab again. It stays open after a reload.
- Raid Prep tooltips (tab and mini view) list on which characters the account stock is - bags, bank and mail per character.

## v1.47.0
- Skill-Up Tracker (mini view): a maximize button ([ ]) next to the close button opens Destroza Crafts on the Skill-Up tab and closes the tracker. Opening the tracker closes the big window.

## v1.46.0
- Writs: the new one-time quests at the supply camp (Dokimi / Marcy Baker) are planned in while you have not done them:
  - "You're Hired!" (after Shipping Label): 3 stocked Waylaid Crates for 3000 reputation. The plan takes the cheapest crate to stock (as on the Favor page), puts the crates and their filling on the Shopping List and adds a quest step to the route.
  - "Special Deliveries" (after You're Hired!): 3 fulfilled Craftsman's Writs for 4000 reputation. Writs handed in since the patch count; a plan with too few writs is topped up with the cheapest ones. Its quest step comes after the writ hand-ins.
  - The quests' reputation counts towards the target first, the writs make up the rest. The status line lists them.
  - Their quest IDs are learned by name when you accept or hand them in; until then they count as open.

## v1.45.0
- Writs: plan up to a reputation standing. "Up to a standing" (replaces "Next standing") lists every standing above yours with the reputation still missing, e.g. "Revered (14,350 rep)". The pick is kept as a standing: the missing reputation is worked out anew from your current standing each time you plan. Typing a number in the field still works and replaces the picked standing.

## v1.44.0
- Writs: updated for the patch of 9 Dec 2026.
  - Craftsman's Writs are one-time quests now (were daily). A writ counts as done when the game marks its quest completed or you handed it in since the patch; it no longer comes back after the daily reset. "done today" reads "done".
  - Reputation: Journeyman 175 (was 75), Expert 225 (was 125), Artisan 300 (was 200). Values learned from hand-ins before the patch and QuestieDB's old values are only used to tell the tier; a hand-in after the patch teaches the new value.
  - Coin pouch: up to 1g / 2g 50s / 6g now. The averages learned before the patch are dropped once; new hand-ins teach the new ones.
  - Expert writs need level 20 and Artisan writs level 35: below that they stay out of the plan (the status line counts them).

## v1.43.2
- Portfolio: the character dropdown has "This character" right under "All characters" - no need to find your current character in the long list.

## v1.43.1
- Portfolio: a character dropdown left of the search ("All characters" or one character, by first name and surname, in class colour). Picking one shows only what that character holds (bags, bank, mail) with its amount, value and gain; the search then filters by item name.

## v1.43.0
- Portfolio: the search finds characters too. Type a character's name - first name, surname or both, in any order, the start is enough ("nil", "destroza", "nil des") - and the list shows everything on that character (bags, bank, mail), with that character's amount, value and gain. The status line names the matching characters. Items whose name matches still show as before.

## v1.42.4
- Raid Prep: the Blasted Lands buffs no longer show "(3 hand-in mats)" behind the name - too long. The tooltip still lists the mats; Jujus keep their E'ko behind the name.

## v1.42.3
- Performance: no lag spike a few seconds after login any more. Portfolio worked out every character's stock and the whole Naowh Ledger 8 seconds after login, only for the "Session:" start value. That value is now taken the first time Portfolio works out your stock in the session (opening the tab or a new AH scan).

## v1.42.2
- Raid Prep: items priced by their hand-in mats show what to buy in small grey text behind the name - "(Frostmaul E'ko)" for Juju Might, "(3 hand-in mats)" for the Blasted Lands buffs (the tooltip lists them). The same in the + Add list.

## v1.42.1
- Raid Prep: Jujus (soulbound, no AH price) are priced by their E'ko: Juju Power by Winterfall E'ko, Juju Might by Frostmaul E'ko, Flurry by Frostsaber, Ember by Shardtooth, Guile by Wildkin, Chill by Chillwind, Escape by Ice Thistle. Witch Doctor Mau'ari gives 3 Juju for 3 E'ko, so one Juju costs one E'ko. E'ko in your bags count as packed (+N) like the Blasted Lands mats.

## v1.42.0
- Portfolio: new option "Count the mailbox" (on by default). Items waiting in your characters' mailboxes - AH purchases, returned auctions, things mailed to a twink - count as yours (Syndicator). The per-character tooltip shows them as "mail".
- Transmutes: the reagent lines in the tooltip show "+N on twinks / mail" when more of a reagent sits on other characters or in a mailbox.

## v1.41.2
- Raid Prep: the Account column missed items in the mailbox (e.g. 1 instead of 11 Flask of the Titans with 10 in the mail). It counts bags, banks and mail of all characters now (Syndicator).

## v1.41.1
- Raid Prep: covered rows (an item counted in another category, e.g. Mongoose under Critical Strike) show a grey icon and their full text - "counted in Agility" was cut off.

## v1.41.0
- Raid Prep: import and export presets. The Presets menu has "Export <preset>...", "Export all presets..." and "Import...". Export shows a short code (starts with DRP1:) to copy - share it or keep it as a backup; Import takes such a code with one or several presets. A preset whose name exists already asks for a new name (suggests "Name (2)").

## v1.40.0
- Raid Prep: new category **Critical Strike** (max 2% total). Elixir of the Grizzly, the Mongoose and the Owl fill it, and every elixir whose effect names +2% crit (Elixir of Sages, of the Whale) is found in game.
- Raid Prep: items that fill more than one category are counted once. Pick Grizzly in Strength and Critical Strike fills itself ("covered", counted in Strength); the same for Phalanx (Health + Armor), Ferocity (Strength + Agility), Cunning (Agility + Intellect) and Elixir of the Sages. Presets that held one item twice keep only its first entry.
- Raid Prep: a warning in the Critical Strike header and the status line when more than one crit source is planned - only 2% count.
- Raid Prep: "Special" is split into Resistance (Gift of Arthas, Juju Ember/Chill), Chili, Immolation, Monster Slaying (Demon/Beast Slaying, out of Combat Potions) and Other. Saved presets move along.
- Raid Prep: new column "Account" right of "In bags" - how many all your characters hold (bags and banks, Baganator/Syndicator or EllesmereUI Bags). The tooltip shows it too.
- Raid Prep: the amount (- / + ) is now the first thing in a row, left of the icon.

## v1.39.0
- New tab **Raid Prep**: a packing list for raid consumables and what a raid night costs.
  - Presets (account-wide), e.g. "Tank Full" and "Tank Budget": new, copy, rename, delete, a default preset for characters without their own pick. Each character remembers the preset it uses.
  - Every buff category is a coloured block in two columns - Buffs (Flask, Strength, Agility, Attack Power, Health, Armor, Physical Damage, Health Regen, Intellect, Spirit, Spell Power, Healing, Mana Regen, Food, Drinks, Weapon Buffs, Blasted Lands, Special, Scrolls) and Combat (Combat, Healing & Mana, Protection and Utility Potions, Resource Recovery, Engineering, Bandages). The note beside each title says how many can be active.
  - "+ Add" opens a searchable list of the category's items (Wowhead Forever's tank guide, Engineering explosives and Naowh's consumables list, sorted by level) with price and bag count. More than one item per category is fine, e.g. a cheaper fallback. Anything else can be dragged from the bags into the picker's slot.
  - Per row: amount per raid night (- / + or type it, Shift-click = 5), in bags (green when packed, red when short), price each and total. Right-click: move up/down, link, remove.
  - Prices are Naowh's AH market price. Blasted Lands buffs (R.O.I.D.S., Lung Juice Cocktail, Ground Scorpok Assay, Cerebral Cortex Compound, Gizzard Gum) have none of their own and are priced by the mats you hand in; the tooltip breaks it down and the bag column shows how many turn-ins your mats are good for. Major Healthstone counts as free.
  - Footer: "Raid night" (everything planned) and "Still to buy" (only what is missing in your bags), scan age badge, warning for items without a price.
  - Sidebar: hide empty categories, count hand-in mats as packed.
- Key binding for the Raid Prep tab. Tabs are a little narrower to make room.

## v1.38.2
- Fix (Writs): items with a random suffix are found in your bags. A writ or crate asks for "Green Lens", your bags hold "Green Lens of Arcane Wrath" - it counts now (as "yours" / free), so it no longer goes on the Shopping List when you already have it.

## v1.38.1
- Portfolio: lag spikes and growing memory. Every refresh read Naowh's price history again for every item you hold (average, series and change - Naowh searches a long string per day for each), and Consider selling made that three reads per item. An item's 14 days are now read once per AH scan and shared by the price change column, Consider selling and the 14-day bars.
- Portfolio: item names arriving (they come in bursts while the list loads) only repaint the list instead of working everything out again.

## v1.38.0
- Portfolio: Slow movers is replaced by Consider selling. An item you hold is listed when its AH price is well over its own 14-day average (Naowh's daily medians, 5+ days of them, 3+ listed) and, if you bought it, sells over what it cost you after the cut. The card and the "Consider selling" view are sorted by how much gold your stack is worth over the average; ^ marks a price still rising, v one falling again after a high. Rows get a SELL tag and the tooltip shows the average, how far over it the price is and the trend.
- Portfolio: "Consider selling at" slider (+5% to +50%, default +15%) replaces "Slow mover after".

## v1.37.1
- Writs: your Merchant's Favor showed "?". It was only looked for in the currency list, which names nothing under a closed header; it is now read by its currency ID (3402). The crate window counts from it, so a Favor total plans only what is missing.

## v1.37.0
- Writs, Merchant's Favor: clicking a crate opens a small window instead of adding it straight away. "One crate on the Shopping List", or type the Favor you want in total and it works out how many crates (with their cheapest filling) get you there, counted from the Favor you have and minus what is in your bags. It warns when the AH lists fewer crates than that. The last total is remembered.

## v1.36.0
- Writs, Merchant's Favor: instead of a plan that picked one crate, an overview of every Waylaid Crate, sorted by what its Favor costs: crate and cheapest filling minus the silver back, per Favor. Crates without an AH price go to the bottom. The tooltip lists every filling with its cost; a click puts the crate and its cheapest filling on Naowh's Shopping List.
- Writs, Merchant's Favor: the sidebar only shows "Use what's in my bags". Target, flight and stop options, coin pouches, crafting, Diplomat, Frequent Flier and the route are for writs and stay on the Reputation goal.

## v1.35.3
- Writs: the requested item was counted as free. QuestieDB for Forever stores 0 as the item count of writ quests, which read as "needs nothing" and showed "bags" at no cost. A writ now asks for at least one item, so its price is taken off the net.

## v1.35.2
- Portfolio: liquid gold counted the character you are on twice. WoW Forever keys characters as "Name Surname-Ruleset", so the live character was not recognised and its gold was added on top of its saved amount. Now asks Syndicator which character is live; the gold tooltip marks it "(live)" and matches the total.

## v1.35.1
- Fix: Portfolio missed everything in your characters' banks. WoW Forever keeps the character bank in tabs (Syndicator: bankTabs), the old bank bags stay empty - so only bags counted (e.g. Runecloth 29 instead of 118). Bank tabs count now, for quantity, value, gain and the per-character tooltip.

## v1.35.0
- Smart search in Portfolio and Profit Crafts: every word you type must be in the name, in any order, as the start of a word or (from 3 letters) anywhere in it - "rapid libram" finds "Libram of Rapidity". Case and punctuation don't matter. Portfolio also searches the category ("elixir" finds every elixir), Profit Crafts the profession.

## v1.34.0
- Portfolio: gold has its own line on top of "All items" (gold coin icon) - value, gain since this session started (and in %), the change over the "Price change over" days and the last 14 days. Hover it for the gold of each counted character. Shown while "Gold on your characters" is on; from now on every AH scan remembers your gold too, so the bars and the change fill up over the next days.

## v1.33.3
- Fix: the Portfolio list was empty since v1.33.1 (the new cache for the 14-day bars was used before it existed, so working out the list stopped at its first step).

## v1.33.2
- Skill-Up Crafts: a scroll step only repaints the visible rows too (the list, status line, warnings and footer stay as they are).

## v1.33.1
- Portfolio: scrolling the table is smooth now. A scroll step only repaints the visible rows - before, every step filtered and sorted all items again, counted the categories, re-read the stock of every character and worked out each row's 14-day bars anew. The bars are now worked out once per item until the next refresh.

## v1.33.0
- Portfolio: gold on your characters (liquid gold) now counts into the portfolio value - the live amount of the character you are on, the last saved amount of the other counted characters (Syndicator / EllesmereUI Bags). The value card shows it as "Gold". Switch: Show > "Gold on your characters" (on by default). Note: the value history jumps once by your gold.
- Portfolio: the left sidebar scrolls when it doesn't fit (the character button at the bottom was cut off).

## v1.32.0
- Key bindings for every tab (Settings > Key Bindings > AddOns > Destroza Crafts): Profit Crafts, Skill-Up Crafts, Transmutes, Portfolio, Writs, plus open / close the window and the Skill-Up Mini-Tracker. A tab's key opens the window on that tab; pressed again while it shows, it closes the window.

## v1.31.1
- Fix: Skill-Up route and Mini-Tracker took a rank step (trainer or Expert book) as done as soon as your skill was past it, e.g. Expert Cookbook at 127 with Cooking 130/150. A rank step now stays open until your max skill shows the new cap.

## v1.31.0
- Skill-Up Mini-Tracker: the right-click menu of a step has "Recipe on the Shopping List" for recipes you can buy (not taught by a trainer), with its Auction House price from Naowh's last scan - so you can buy it at the AH instead of walking to the vendor.

## v1.30.0
- Skill-Up (Cooking, First Aid, Fishing): Expert (up to 225) comes from a book, not the trainer. The route now shows "Book: Expert Cookbook" (Expert First Aid - Under Wraps, Expert Fishing - The Bass and You) with its Auction House or vendor price as the step's cost, "in bags - use it" when you have it, and the Mats button puts the book on Naowh's Shopping List. The Mini-Tracker shows the book too; a click puts it on the Shopping List.
- Artisan of these professions shows "needs a quest first".

## v1.29.0
- Portfolio: the price change column can look back 1 to 13 days instead of a fixed 7 (Signals > **Price change over**, default 7 days). The column header shows the chosen days, e.g. "3d". Naowh keeps two weeks of daily prices, so 13 days is the most. Slow movers still use the 7-day trend.
- New Disenchant icon (solid purple crystal), the same as in Destroza QoL, so it is easier to see.

## v1.28.0
- New **Profiles** tab instead of the Profiles button in the title bar.
- Shared Destroza Profiles (v2): the profile panel can sit inside a tab; the stand-alone window with every Destroza addon stays (QoL > Character Setup > Destroza Profiles).

## v1.27.0
- Portfolio: the stock of all characters (bags and bank) now comes from Syndicator, Baganator's data addon. Without it EllesmereUI Bags' offline inventory as before, else only the character you are on. Each character shows up once it has logged in with Syndicator (bank: once the bank was opened).

## v1.26.0
- Profit Crafts and Skill-Up: three icon buttons in the top row switch the ways to sell results on and off - Vendor, Disenchant and Auction House. Same settings as the switches in the sidebar; on = icon in colour with an accent border, off = greyed out.
- Profit Crafts: the three buttons replace the "AH sale" button.

## v1.25.0
- Queue menu (right-click a recipe, or the Queue button at the auction house): the first option is now always **30 min crafting** - the time you can craft without being logged out as AFK.
- Recipes that need an Iron Oven (cooking) or a camp station (Tanning Rack, Spinning Wheel, Sewing Machine, Loom) also offer **15 min at the station** and **15 min with safety net** (minus the Iron Oven safety net from Advanced).
- Popups and right-click menus close on a left-click anywhere else - and that click does nothing else, so it no longer opens the menu again on the row below.

## v1.24.1
- Profit Crafts: the sidebar scrolls with the mouse wheel (thin EllesmereUI-style bar) when it doesn't fit, instead of the window growing past the screen with Advanced open. The mouse wheel over a slider now scrolls the sidebar instead of changing the value (on every tab).

## v1.24.0
- Profit Crafts: the list is worked out only when you ask for it - Refresh, Check live, the auction house button, right-click on the minimap button or a changed setting. Opening the window, a finished AH scan, bag changes and skill points no longer recalculate by themselves; instead the Refresh button glows in the accent colour when new data is in (checked every 2 seconds while the window is open, inputs only). Before the first calculation the list says to press Refresh.

## v1.23.1
- Uniform style across the Destroza addons: buttons are 22 px (normal), 18 px (small) or 28 px (large) high - the 20, 24, 26 and 34 px ones moved to these sizes.

## v1.23.0
- The "Vendor Crafts" tab is now "Profit Crafts" (the auction house button reads "Profit Crafts live").
- Profit Crafts: three ways to sell, like on the Skill-Up tab - "Sell results to a vendor", "Disenchant results" (expected dust/essences at AH prices after the cut, from Naowh's tables) and "Sell results on the AH". Of the ticked ways the one that pays most counts; disenchanted rows show a purple DE before the profit, the tooltip lists each way.
- Skill-Up: the route is planned only with the new "Plan Route" button (was "Refresh"), or after deliberate route actions (picking an alternative, Reset my picks, Lock route, Check AH, buying for the route). Opening the tab, switching profession, changing a setting or a skill point no longer plan by themselves - that took seconds. The button glows in the accent colour while the route is out of date.

## v1.22.2
- Skill-Up: switching on "Auction House" could make the route dearer. Crafts were picked as if the AH took every result, but the totals only sell "AH: max share of listings" there and the rest via vendor/disenchant. The route is now also planned with what each AH craft really brings in and with the fallback value alone, and the cheapest one is kept, so the AH never makes a route worse.
- Skill-Up: the sidebar scrolls (mouse wheel, thin EllesmereUI-style bar) when Advanced doesn't fit the window, so the Legacy talents at the bottom are no longer cut off.

## v1.22.1
- Skill-Up: "Lock route" is now a switch with a lock symbol instead of a button (same style as the lock switches in Destroza_QoL).

## v1.22.0
- Vendor Crafts: favorite star in front of every row (click to star / un-star), as on the Portfolio tab. It is the same star as in Naowh's profession window (per character), so both stay in sync.
- New switch under Recipes: "Favorites first" - starred recipes stay on top whatever you sort by. "Naowh favorites only" is now called "Favorites only".
- Row menu: "Add to favorites" / "Remove from favorites".

## v1.21.0
- Skill-Up Tracker rebuilt as a step list: every step of the route in order with icon, number of crafts, name and skill range, trainer steps included.
  - An arrow and a highlight mark the step you are on; it shows the crafts left, the chance and a bar for how far you are in its skill range.
  - Steps you don't have the materials for (bags + bank) are greyed out; finished steps are struck through. Switch "Show finished steps" (on by default) to hide them.
  - Hover a step: the materials for its crafts (have / need), what is missing, where to learn an unknown recipe.
  - Click a step: menu - queue its crafts, materials on the Shopping List, alternatives, waypoint to where you learn it. Click a trainer step: waypoint to the nearest trainer.
  - Up to 14 steps at once, the mouse wheel scrolls; the list keeps the current step near the top.

## v1.20.6
- Performance while crafting:
  - Skill-Up Tracker: a skill point no longer plans the whole route again - the Tracker just moves on along the route it has. Only a newly learned recipe (or Refresh) plans again.
  - A skill point no longer re-reads which recipes your character knows (only after learning one).
  - The profession window's recipe requirements (rods, tools) are read once per opened window instead of after every craft.
  - The "Queue bags full" / "Iron Oven" buttons in the profession window update at most once a second while your bags change.

## v1.20.5
- Vendor Crafts: a click on a row (left or right) and on the "Best for you now" Queue button opens the menu - nothing is queued by accident any more. New in the menu: "15 min crafting (N crafts)" for your planned crafting time, with the Iron Oven safety net for cooking; "Bags full" shows what really fits; then choose the amount, ignore, link.
- The amount menu's "Planned time" also subtracts the safety net for cooking.

## v1.20.4
- Auction house Top 3, "15 min": cooking recipes now subtract the Iron Oven safety net (Vendor Crafts > Advanced, default 10 crafts), as "Queue Iron Oven 15 min" in the profession window does - in the numbers, the ranking and the Queue menu. The line shows it, e.g. "15 min: 290 crafts (-10 safety)".
- Queue menu at the auction house: "Bags full" shows how many crafts really fit in your bags (it showed the AH supply, e.g. 999).

## v1.20.3
- Skill-Up Crafts: tools you need for the route (Arclight Spanner, Gyromatic Micro-Adjustor, Blacksmith Hammer) and don't have in your bags are now crafted in the route as soon as your skill allows it, marked "(tool - you have none)". Buying is only planned when the tool can't be made yet or buying costs less than half. Also in a locked route.
- Skill-Up Crafts: the buttons under the route slider fit the sidebar again ("Start: my skill", "Target: max").

## v1.20.2
- Performance: opening the window on Vendor Crafts no longer recalculates every recipe when nothing changed (same AH scan, bags, skills and professions, last calculation under a minute old) - it only repaints the list. Any change, a setting or Refresh still recalculates.

## v1.20.1
- Performance: opening Vendor Crafts (and the auction house panel / profession window buttons) no longer stutters as hard. The "how many crafts fit in your bags" check was the expensive part: it is now about 5x faster (no new tables per step, item data read once per recipe, early stop) and remembered until your bags change, so the list, the top pick and the AH panel don't each work it out again. Results are the same as before.

## v1.20.0
- Auction house Top 3 panel:
  - The switch is account-wide again and off by default - turn it on right at the auction house (or in the window).
  - New choice on top: "15 min" (your planned crafting time, default) or "Bags full". It decides which 3 crafts are shown and what Spend, Sell for and Net profit mean.
  - New switch "Sell results on AH" right in the panel (the same setting as in the window).
  - Queue opens a menu: planned time (e.g. 15 min crafting), bags full, or choose the amount.

## v1.19.0
- Right-click on a row now opens a menu instead of running an action, on every tab with a list:
  - Vendor Crafts: queue bags full, queue an amount (1 stack, half the bags, planned time, own number), ignore / stop ignoring the recipe, link in chat.
  - Skill-Up Crafts: alternatives for the step, queue the step, its materials on the Shopping List, where to learn it, link in chat; finished steps: clear them; training rows: where to train, waypoint.
  - Transmutes: materials for the "crafts per left-click" or bags full (one craft for cooldowns), ignore / stop ignoring, link in chat.
  - Portfolio uses the same menu.
- Ignore recipes on Vendor Crafts (also out of the top pick and the auction house top 3) and crafts on Transmutes. New switches "Show ignored recipes" / "Ignored crafts" list them again, greyed out.
- Left-clicks work as before.

## v1.18.5
- Portfolio: weapons and armor are left out by default (new switch Show > "Gear (weapons, armor)"). Bind-on-pickup, quest and account-bound items never count.

## v1.18.4
- Portfolio: the characters moved into a popup ("Characters: X of Y counted" in the sidebar) - with many characters the list ran out of the window. "All" counts every character again.
- Portfolio: sorted column like in Vendor Crafts - sort arrow, accent-coloured header and the whole column lightly tinted.
- Portfolio: right-click on an item (list and cards) opens a menu: add to / remove from favorites, ignore / stop ignoring, show only this category, search on the auction house (while it is open), link in chat, reset held time. The star still toggles a favorite with one click.
- Portfolio: ignore items. Ignored items leave the list, the value, the cards and the alarms; Show > "Ignored items" lists them again (greyed out).

## v1.18.3
- Fix: the "Top 3 at the auction house" switch could not be turned off.

## v1.18.2
- "Top 3 at the auction house" is now saved per character, and there is a switch for it right at the auction house (under Naowh's Scan Prices button), so characters that don't use it never see or calculate the panel. The switch in the window does the same.

## v1.18.1
- New option under Vendor Crafts > Advanced > Best for you now: "Top 3 at the auction house" (on by default). Off: the panel under Naowh's Scan Prices button is not built and no vendor craft is recalculated when you open the auction house - no short stutter on opening.

## v1.18.0
- New tab **Portfolio** replaces the Broker. Nothing to enter by hand any more:
  - Stock: bags and bank of all your characters (EllesmereUI's offline inventory; without EllesmereUI Bags only the current character).
  - Purchase prices: Naowh Forever's Ledger (AH and vendor purchases and sales of all characters). Cost basis is a moving average: each purchase adds to it, each sale takes out at the average.
  - Value now: Naowh market price minus the 5% AH cut. Gain/loss in gold and percent per item; the gain is the highlighted value.
- Cards on top: Portfolio value (with value history per AH scan, change this session / 7 / 30 days), Top gainers and Top losers (click "by %" to rank by gold), Realised profit (7 days / 30 days / all), Slow movers.
- Views: All, Gainers, Losers, Rebuy, Slow movers; categories (Elixirs, Potions, Flasks, Food, Herbs, Ores, Bars, Cloth, Leather, Enchanting, ...) and a search box.
- Favorites: star or right-click a row. Own category, optionally on top, and a price alarm after each new AH scan when a favorite moved by a set percent (chat + sound).
- Rebuy signal (blue): the AH price is below what you paid on average. Slow mover (orange): in stock for a set number of days and not gaining.
- Characters can be left out of the stock in the sidebar. 14-day price sparkline and 7-day change per item from Naowh's price history.
- The old Broker data (lots, watchlist) is removed from the saved variables.
- Sliders only recalculate when you let go of them (mouse wheel: after a short pause). Dragging the Skill-Up route handles no longer stutters.
- Skill-Up Crafts: new narrow "Sell" column with an icon for what to do with each step's results (Vendor, Disenchant or Auction House; two icons when only part fits on the AH). Hover for the details.

## v1.17.1
- Iron Oven safety net: default raised from 5 to 10 crafts (about 30 sec at a 3 sec cast); 15 sec was too tight in practice. If you still had the old default of 5, it moves to 10 once.

## v1.17.0
- New option under Recipes: "Naowh favorites only" (off by default). The list only shows recipes you starred as favorite in Naowh's profession window; starring or un-starring a recipe updates the list right away. Favorites are per character, as in Naowh. Reset filters turns it off again.

## v1.16.1
- Profession window buttons now say what the number is ("Bags full: 320 crafts", "Iron Oven 15 min: 295 crafts") and grow with their label, so the text no longer runs past the edge.

## v1.16.0
- New in Naowh's profession window, under Queue bags full: "Queue Iron Oven 15 min (N)" for cooking recipes. Empties Naowh's Craft Queue and Shopping List, then queues as many crafts as you can cook in the 15 minutes an Iron Oven stands, minus a safety net (default 5 crafts) so you have time to start. Never more than fit in your bags; counts Cookie's Stirring Rod when it is on.
- New option under Vendor Crafts > Advanced > On click: Iron Oven safety net (0-20 crafts, default 5).

## v1.15.0
- New option under Advanced: Cookie's Stirring Rod (with the item's icon). On: cooking crafts count as 25% faster, so their gold per hour and the crafts in the planned time go up. The row tooltip notes "Stirring Rod" next to the time per craft.
- The option is greyed out when none of your characters can use wands (Mage, Priest, Warlock).

## v1.14.2
- Auction house top 3: left-click Queue (bags full) also rounds down to full reagent stacks; the line shows the rounded number ("-> 480 (full stacks)") and Spend, Sell for and Net profit for it. Right-click amounts stay as you choose them.

## v1.14.1
- Queue bags full rounds down so every reagent is bought in full stacks (e.g. 480 instead of 481).

## v1.14.0
- New in Naowh's profession window: "Queue bags full (N)" under Add to Queue. Empties Naowh's Craft Queue and Shopping List, then queues as many of the shown recipe as fit in your free bag slots (reagents and results, 1 slot kept free). N updates with the recipe and your bags.
- /dcq looks for Naowh's button again by hand.

## v1.13.1
- Auction house top 3: always ranked by the net profit shown (bags full, live when checked), also with "Top pick by planned time" on. Before, the order could follow the 30-minute profit while the columns showed the bags-full numbers.

## v1.13.0
- Auction house panel shows the top 3 crafts instead of one, as a small table: name and crafts, Spend, Sell for, Net profit (highlighted), and a Queue button per line. Each Queue empties Naowh's Craft Queue and Shopping List first.

## v1.12.2
- Auction house panel: three boxes under the best pick - Spend (reagents for all crafts), Sell for (what the results bring back) and Net profit (highlighted in your accent colour). Same crafts as Queue would use: live prices when checked, otherwise bags full or the planned time.

## v1.12.1
- Auction house: the Queue button of the best pick empties Naowh's Craft Queue and Shopping List first (left- and right-click), so only that craft and its reagents are on them. Nothing is emptied when the live check finds that no craft pays off.

## v1.12.0
- Skill-Up Crafts: the profession list looks like Vendor Crafts (icons, switches) and shows your skill next to each profession; professions you don't have are grey.
- Skill-Up Crafts: start and target are now one bar with two handles. Drag a handle or click the bar, type the numbers, mouse wheel moves the target (Shift: the start). A yellow tick marks your skill. Locked while the route is locked.
- Buttons "Start at my skill" and "Target: max for level" below it; the start slider under Advanced is gone.

## v1.11.7
- Skill-Up Crafts: recipes behind a reputation or sold only by a dungeon vendor (e.g. Conductive Shield Coating from Lokhtos in Blackrock Depths) are never picked automatically, also not in a locked route. They stay in the alternatives, marked orange, and you can still pick them yourself.
- "(your pick)" now only marks crafts you really picked in the alternatives, not every step of a locked route.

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
- Removed the AH sell chance again (not reliable enough at a glance).
- Warning chips above the list: when they don't fit next to the search bar, a single chip ends in "..." and several chips show only their "!" - hover for the full text.

## v1.11.0
- AH sell chance: with "Sell results on the AH" on, a coloured square before the profit shows how well the result sells on the auction house (green: sells well, yellow: slowly, red: hardly, grey: not enough data).
- Estimated from Naowh Forever's market history (listings per day over 14 days, price trend) and your own AH sales of the last 30 days; the row tooltip shows the details.

## v1.10.0
- Professions: with "Show all professions" on, clicking a single profession now switches to showing only that one.
- Professions: every profession switch has its icon.
- Options that have no effect right now are greyed out and their tooltip says why (e.g. "Count all my characters", "Buy reagents on the AH", "AH sale: min listings").
- Tooltips added for options that had none.
- AH scan age is shown as a coloured badge: green under 1 h, yellow up to the warning age, red after it.
- Crafts checked live get a small blue tick in front of their numbers.
- Empty list: clearer hints (no AH scan yet, search, Naowh not loaded) and a "Reset filters" button when the filters hide everything.
