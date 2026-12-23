# WIP dungeon team

Run `loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/gaston1799/RobloxLua@wip/cdn.lua"))()` on each account to install and start the WIP script. The CDN loader resolves the latest branch commit through GitHub and downloads that exact installer through jsDelivr. The executor needs HTTP requests, `readfile`, `writefile`, and `queue_on_teleport` for coordination and teleport persistence.

On the coordinator PC, run `powershell -ExecutionPolicy Bypass -File tools/start-team-coordinator.ps1 -BindAddress <LAN-IP>`. Share the resulting URL and the locally generated `tools/team-key.txt` with your own devices. The key is stored as plaintext on each client and sent over your LAN via HTTP. Keep it private and use a trusted network. The coordinator PC can be different from the lead account's PC.

In each account's Team panel, enter the same URL and key and save the connection. On one account, assign unique indices to the visible team members, select the leader, and publish the roster. Each account must run the script and connect. After a teleport, the team waits until all accounts report ready in the leader's server. Followers attempt to join the leader if separated; this depends on executor and game support and can fail for full or restricted servers. The coordinator runs until its process stops or the PC reboots.

Auto Dungeon gathers the team at the entrance pad; its in-game behavior still needs verification. After changing `wip.lua`, run `tools/build-wip-teleport-installer.ps1` and publish both the updated WIP script and generated installer. Do not commit `team-key.txt` or `team-roster.json`.

For private-server testing, install or reload `tools/private-server-sync` on every bot PC and sign into the matching Roblox account in its browser. Enter the LAN key and sync. Enable **Private test** on the leader with B or the UI: it waits for the roster, chooses a shared server with nobody live in it when possible (the team's current server first, then 0 playing), otherwise a shared running server, and pauses dungeon entry. A non-roster account can keep the server open from a phone. If no running instance is reported, the leader extension attempts a browser launch. A full Roblox restart may require an executor auto-execute setup or manually running WIP again. See the extension README for the exact setup and verification limitations.

**Use public** on the leader selects public servers only and does not require private-server reports. Turn it off to use shared private servers. All roster accounts follow the leader setting.
