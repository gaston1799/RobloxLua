# WIP private-server sync

On each PC, sign into the bot's Roblox account in Chrome or Edge. Extract this folder, open `chrome://extensions` (or `edge://extensions`), enable Developer mode, choose **Load unpacked**, and select this folder. Open **WIP private servers**, enter the LAN team key, and click **Save key and sync**. The coordinator is fixed to `192.168.7.93:18765`; if its address changes, update the extension host permission and coordinator constant before reloading the extension.

The extension uses the browser's existing signed-in Roblox session. It does not read the browser cookie store or send Roblox cookies or access codes to the LAN coordinator. It sends only the signed-in user ID, the experience's place ID, private-server numeric IDs, display names, and owner IDs when available. The LAN key is saved in the browser's local extension storage; the LAN connection uses HTTP, so use it only on a trusted network.

The popup displays the intersection after all accounts in the published WIP roster have sent complete, fresh lists. Lists are refreshed every five minutes while the browser is running and expire after eleven minutes. Click **Sync now** to update the view. A Roblox permission can change after a report, and links or servers not returned by the listing endpoint cannot be inferred. The initial experience is `5712833750`.

Shared servers with a roster account as the reported owner appear first. The first such server is marked Preferred. Missing or contradictory owner IDs do not establish ownership. Existing 0.1.0 extensions can still report their lists, but at least one updated extension must report an owner ID for ownership to be identified.

This version lists shared servers; it does not automatically join them. To test, open the experience's Servers tab and select the desired server, then confirm all accounts can enter. Joining VIP servers by specific ID depends on Roblox's supported server-side routing and permissions, so automatic join is not assumed here.
