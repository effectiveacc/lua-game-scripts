# lua-game-scripts

Lua scripts that automate events and tools in **Growtopia**, a multiplayer sandbox game. They run on a Lua bot client's scripting API.

I built them with AI coding tools: I designed what each script should do, tested it live in the game, and had the bugs fixed until it ran reliably.

## Scripts

| Script | What it does |
| --- | --- |
| `quiz_spleef_host.lua` | Runs a quiz every minute and a last-one-standing arena game every 5 minutes, with no one at the keyboard. Pays prizes, checks they were picked up, and keeps a saved winners list. |
| `WorldBlocksScanner.lua` | Exports every tile of a game world to text: a blueprint file and an item-totals file. |
| `LAGGERKICKER.lua` | Watches for idle players in an arena zone or the whole world and removes them after 2 seconds. Admins switch modes from chat. |

## Quiz and arena host: highlights

- 160+ questions across faith, history and general knowledge, accepting answers in English and Indonesian.
- Questions come from a shuffled deck, so none repeat until all have been asked.
- The arena opens and closes floor gates in random patterns, then confirms the winner with three head-counts in a row.
- Fairness rules: 5 quiz wins and 3 arena wins per player per 24 hours, cool-downs between wins, and the prize passes to the runner-up if the winner is still sitting out.
- The winners list is saved to a file, so limits survive a restart.
- In one logged session it ran for about two hours unattended and paid out 20 prizes.

## Running a script

1. Put the bot in the world you want to run it in.
2. Load the script in the bot client's script tab.
3. Change the settings at the top of the file (positions, prize item, whitelist) to suit your world.
