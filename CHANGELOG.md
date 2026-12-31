# Changelog

## v0.1.1-alpha

Fixed a rare bug: when you logged in again or typed `/reload`, your session could lose the places you'd been to. The history then named it after the place where it began, even if you spent more time somewhere else, and didn't show your time in each place when you pointed at it.

The XP and XP per hour were always right. An older session that lost its places doesn't get them back.

Coming from v0.1.0-alpha, `/reload` is enough.

[How to install](https://github.com/chesterkmr/goblinhub-xp#install), and where to [report a problem](https://github.com/chesterkmr/goblinhub-xp#report-a-problem).

## v0.1.0-alpha

The first version of GoblinHub XP. It shows your XP per hour, how long your next level will take at that rate, and how much of your XP came from kills, quests and other sources.

- To open the tracker, click the button with the letters XP at the upper left of your minimap, or type `/goblinxp`. Then press Start.
- Right-click the button for the options. If it lies on another addon's button, drag it along the edge of the minimap.
- When you log out, your session is paused, and nothing counts until you press Resume after your next login. The button has a small pause sign until then.
- Reset ends a session and saves it to a history with the sessions of all your characters. If it's under one minute or nothing was counted, it isn't saved.
- When you enter a dungeon or raid, a running session of at least one minute is saved too, and a new one starts. If it's the dungeon you were in last, the session goes on.
- If the game crashes, everything since your last login or `/reload` is lost, including the sessions you saved in that time.

If the game is running while you install the addon, restart it, because `/reload` isn't enough.
