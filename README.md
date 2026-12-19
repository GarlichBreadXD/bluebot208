# BlueBot208

A small Discord moderation and welcome bot written in Lua with [Discordia](https://github.com/SinisterRectus/Discordia) on the Luvit runtime.

## Features

- Deletes messages containing configured blocked words (case-insensitive and punctuation-normalized).
- Slash commands `/kick`, `/ban`, `/clear`, `/welcome setup`, `/ping`, and `/help`, plus prefix equivalents for moderation, ping, and help.
- `/welcome setup channel` saves a welcome channel per server and pings each joining member in that channel.
- Members with **Manage Messages** are exempt from the blocked-word filter; moderation commands require their matching Discord permissions. Welcome setup requires **Manage Server**.

## Setup

1. Install [Luvit](https://luvit.io/) and Discordia:

   ```sh
   lit install SinisterRectus/discordia
   ```

2. Install the Discordia interaction extension. Its README currently recommends cloning it directly into `deps`:

   ```sh
   git clone https://github.com/Bilal2453/discordia-interactions.git ./deps/discordia-interactions
   ```

3. Create a Discord application and bot in the [Developer Portal](https://discord.com/developers/applications). Enable **Message Content Intent** and **Server Members Intent** under **Bot > Privileged Gateway Intents**. Invite the app with both the `bot` and `applications.commands` scopes.
4. Give the bot View Channels, Send Messages, Read Message History, Manage Messages, Kick Members, and Ban Members permissions. Keep its role above members it should moderate.
5. Set the token and optional IDs in the environment, then run the bot:

   ```sh
   export DISCORD_TOKEN="your-bot-token"
   export GUILD_ID="your-test-server-id" # optional; guild commands appear immediately
   luvit main.lua
   ```

   If `GUILD_ID` is omitted, BlueBot208 registers global commands, which can take time to appear. Use `/welcome setup` and select a text or announcement channel to configure welcomes. The selected channel is saved in `welcome_channels.json` in the bot's working directory; keep that file writable and persistent across restarts. `WELCOME_CHANNEL_ID` remains available as a fallback for servers without a saved setting. Never commit your bot token.

## Commands

- `/help` or `!help` — show available commands.
- `/ping` or `!ping` — check whether BlueBot208 is online.
- `/welcome setup channel` — select this server's welcome channel (requires Manage Server).
- `/kick member reason` or `!kick @member [reason]` — kick a member (requires Kick Members).
- `/ban member reason` or `!ban @member [reason]` — ban a member (requires Ban Members).
- `/clear amount` or `!clear <1-100>` — delete 1–100 recent messages in the current channel (requires Manage Messages). Discord does not allow bulk deletion of messages older than 14 days.

Edit `blocked_words.lua` to tailor the filter to your server. It matches whole words after lowercasing and replacing punctuation with spaces; it is a basic filter, not a complete moderation solution.