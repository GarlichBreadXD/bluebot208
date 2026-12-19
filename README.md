# BlueBot208

A small Discord moderation and welcome bot written in Lua with [Discordia](https://github.com/SinisterRectus/Discordia) on the Luvit runtime.

## Features

- Deletes messages containing configured blocked words (case-insensitive and punctuation-normalized).
- `!kick @member [reason]` and `!ban @member [reason]` moderation commands.
- `!clear <1-100>` deletes recent messages in the current channel, including the command message. Discord does not allow bulk deletion of messages older than 14 days.
- Posts a welcome message when a member joins, if `WELCOME_CHANNEL_ID` is configured.
- Members with **Manage Messages** are exempt from the blocked-word filter; moderation commands require their matching Discord permissions.

## Setup

1. Install [Luvit](https://luvit.io/) and Discordia:

   ```sh
   lit install SinisterRectus/discordia
   ```

2. Create a Discord application and bot in the [Developer Portal](https://discord.com/developers/applications). Enable **Message Content Intent** and **Server Members Intent** under **Bot > Privileged Gateway Intents**.
3. Invite the bot with View Channels, Send Messages, Read Message History, Manage Messages, Kick Members, and Ban Members permissions. Keep the bot's role above members it should moderate.
4. Set the bot token and welcome channel ID in the environment, then run the bot:

   ```sh
   export DISCORD_TOKEN="your-bot-token"
   export WELCOME_CHANNEL_ID="your-welcome-channel-id"
   luvit main.lua
   ```

   `WELCOME_CHANNEL_ID` is optional; without it, join events are ignored. Never commit your bot token.

## Commands

- `!help` — show available commands.
- `!kick @member [reason]` — kick a member (requires Kick Members).
- `!ban @member [reason]` — ban a member (requires Ban Members).
- `!clear <1-100>` — delete up to 100 recent messages (requires Manage Messages).

Edit `blocked_words.lua` to tailor the filter to your server. It matches whole words after lowercasing and replacing punctuation with spaces; it is a basic filter, not a complete moderation solution.