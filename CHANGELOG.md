# Changelog

## v0.1.3-alpha

Fixed: the history showed your sessions left of the middle while there were five or fewer. They're centered now.

Coming from an older version, `/reload` is enough.

[How to install](https://github.com/chesterkmr/goblinhub-xp#install), and where to [report a problem](https://github.com/chesterkmr/goblinhub-xp#report-a-problem).

## v0.1.2-alpha

After Reset, the tracker now shows what you've just saved: your XP per hour, and the amounts grayed out. The small window has a Reset button too, and you can clear your whole history at once.

- These amounts stay until you press Start, delete that session, log in again or type `/reload`. How long the session took is in the history.
- Reset in the small window is the round arrow on the right, just below the X. Like the one in the large window, it doesn't ask first.
- "Clear History" in the history window deletes the saved sessions of all your characters. It asks first and says how many, but there's no way back. Your current session, your settings and the history of GoblinHub Gold are kept.
- With a gamepad, you now have to select the box with the question before you can press Delete or Cancel, also after the red X of a single session. It's meant to keep a quick second press from deleting anything.
- Without a session, the tracker says so in words instead of showing dashes, and so does an empty history.
- The length of a saved session is now written as "42 Min" instead of a clock with seconds.
- Both windows are darker, so the chat behind them hardly shows through.

Coming from v0.1.1-alpha, `/reload` is enough.

## v0.1.1-alpha

Fixed a rare bug: when you logged in again or typed `/reload`, your session could lose the places you'd been to. The history then named it after the place where it began, even if you spent more time somewhere else, and didn't show your time in each place when you pointed at it.

The XP and XP per hour were always right. An older session that lost its places doesn't get them back.

Coming from v0.1.0-alpha, `/reload` is enough.

## v0.1.0-alpha

The first version of GoblinHub XP. It shows your XP per hour, how long your next level will take at that rate, and how much of your XP came from kills, quests and other sources.

- To open the tracker, click the button with the letters XP at the upper left of your minimap, or type `/goblinxp`. Then press Start.
- Right-click the button for the options. If it lies on another addon's button, drag it along the edge of the minimap.
- When you log out, your session is paused, and nothing counts until you press Resume after your next login. The button has a small pause sign until then.
- Reset ends a session and saves it to a history with the sessions of all your characters. If it's under one minute or nothing was counted, it isn't saved.
- When you enter a dungeon or raid, a running session of at least one minute is saved too, and a new one starts. If it's the dungeon you were in last, the session goes on.
- If the game crashes, everything since your last login or `/reload` is lost, including the sessions you saved in that time.

If the game is running while you install the addon, restart it, because `/reload` isn't enough.
