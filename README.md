# GoblinHub XP

A WoW Forever addon that shows how much XP you make per hour and how long your next level will take at that rate.

- It splits your XP into kills, quests and everything else.
- Finished sessions go into a history for all your characters, so you can see where you level fastest.
- A button at the minimap opens the tracker and shows when your session is paused.

You don't need any other addon for it. It's still in development, and its own texts are in English, whatever language your game is in.

[Install](#install) · [Commands](#commands) · [Report a problem](#report-a-problem)

## The tracker

Click the round button with the letters XP, at the upper left of your minimap, and press Start. After one minute you see your XP per hour. Below it are the time to your next level, your rested XP, and how much came from kills and quests. "Other" is everything else, such as discoveries.

- Only XP you get while a session is running counts. If you close the window, the session keeps running.
- When you log out, the session is paused, and nothing counts until you press Resume after your next login. Until then the button at the minimap has a small pause sign.
- Reset ends the session and saves it to the history. It doesn't ask first, and a session under one minute or with nothing counted isn't saved.
- After Reset, the tracker shows the XP per hour of the session you've just saved, with its amounts grayed out. They stay until you press Start, delete that session, log in again or type `/reload`.
- When you enter a dungeon or raid, a running session of at least one minute is saved the same way, and a new one starts. If it's the same dungeon as before, the session goes on instead, so press Reset and Start between two runs if you want them apart.
- If the game crashes, everything since your last login or `/reload` is lost, including the sessions you saved in that time.

The bar is your level. Its bright part is the XP from this session, the dark part is what you had before, and the thin strip shows how far your rested XP reaches.

If the window takes up too much room, click the arrow in its title bar. The small window has your XP per hour, how long the session has run, a button to start and pause, and a round arrow on the right for Reset. Reset doesn't ask first here either, and it's just below the X. Point at the window to see the rest.

## The history

The History button in the large window shows the saved sessions of all your characters, each named after the place where you spent the most time. Point at a session to see where its XP came from. The red X that appears deletes it, but asks you first.

"Clear History" below the list deletes all saved sessions of all your characters. It asks you first and says how many, but there's no way back. Your current session, your settings and the gold history of GoldStacks are kept.

At the top is your best session. It's picked from sessions of at least 10 minutes that ended at your present level or up to 2 levels below it, so it can change when you level up.

## The button at the minimap

Click it to show or hide the tracker, right-click it for the options, and drag it to move it along the edge of the minimap.

- At first it may lie on another addon's button. Drag it away once, and it stays where you put it.
- Addons that arrange or fade the buttons at the minimap, such as BasicMinimap and SexyMap, leave this one alone.
- To hide it, untick "Minimap button" in the options. You can still open the tracker with `/goblinxp` or from the game's addon list at the minimap.

The options also have the text size, and Reset Position for windows you've moved.

## Install

1. Open the [Releases page](https://github.com/chesterkmr/goblinhub-xp/releases). Under Assets of the newest version, download the zip whose name starts with `GoblinHubXP`, not "Source code".
2. Unzip it into `World of Warcraft/_forever_/Interface/AddOns`, so that `AddOns/GoblinHubXP/GoblinHubXP.toc` exists.
3. Start the game. If it's already running, restart it.

To update, replace the old `GoblinHubXP` folder with the new one and restart the game. Your settings, sessions and history are kept.

If the game lists GoblinHub XP as out of date, tick "Load out of date AddOns" in the AddOns list.

## Commands

| Command | What it does |
|---|---|
| `/goblinxp` | Shows or hides the tracker |
| `/goblinxp options` | Opens the options |

## Report a problem

Open an issue on the [Issues page](https://github.com/chesterkmr/goblinhub-xp/issues). Say which version of GoblinHub XP you have, which language your game is in and what you did, and add a screenshot or the text of the Lua error.

If XP was counted wrongly, add a screenshot of its line in the chat. If it's about the button, say which other addons change your minimap.

## Development

There's no build step. `sh tools/check.sh` runs all checks and needs `luacheck` and `luajit`. On Windows, run it in Git Bash.

## License

MIT, see [LICENSE](LICENSE).
