# WIP private-server sync and test mode

On each bot PC, sign into that bot account in Chrome or Edge. Extract this folder, open `chrome://extensions` (or `edge://extensions`), enable Developer mode and load the unpacked folder. Enter the existing LAN team key in the popup and click **Save key and sync**. When upgrading, extract over the existing unpacked folder and reload it so the saved key remains available. The coordinator is fixed to `192.168.7.93:18765`.

Keep the browser running. The extension refreshes the signed-in account's private-server list every 30 seconds. It sends numeric server IDs, names, owner IDs and running instance IDs to the LAN coordinator, but never Roblox cookies, server access codes, CSRF tokens or authentication tickets. The LAN key is stored in extension storage; the LAN connection uses HTTP and requires a trusted network.

A shared running server is preferred, then a team-owned server when options are otherwise equivalent. A non-roster player on a phone may keep a private server open; that player does not need WIP or this extension. Actual permission to join is checked by Roblox when the bot tries to enter.

To test, update WIP on each bot, turn **Private test** on for the leader (button or B), and leave the browser signed in to that leader. The team waits for all selected accounts and shared-server reports. Test mode pauses dungeon-pad movement, even if Auto Dungeon is enabled. A known running instance is joined from the Roblox client; if no instance is reported, the leader extension attempts to launch the private server in a new browser tab. Turning test mode off stops future test launches. The browser handoff can restart Roblox; queue-on-teleport alone does not guarantee that WIP restarts in a fresh client. The executor needs a separately configured auto-execute loader, or the user must run WIP again.

The protocol handoff and actual in-game join can be blocked by browser prompts, Roblox account restrictions, stale reports, the executor or game behavior. The popup's last launch status reports a browser handoff, not proof of an in-game join. Check the actual character and WIP team status.
