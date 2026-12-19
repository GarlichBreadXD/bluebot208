local discordia = require('discordia')
require('discordia-interactions')

local fs = require('fs')
local json = require('json')
local blockedWords = require('./blocked_words')
local token = os.getenv('DISCORD_TOKEN')
if not token or token == '' then
	error('DISCORD_TOKEN is required')
end

local welcomeChannelId = os.getenv('WELCOME_CHANNEL_ID')
local guildId = os.getenv('GUILD_ID')
local prefix = '!'
local settingsPath = 'welcome_channels.json'
local optionType = {
	string = 3,
	integer = 4,
	user = 6,
	channel = 7,
	subcommand = 1,
}

local function loadWelcomeChannels()
	local contents, err = fs.readFileSync(settingsPath)
	if not contents then
		if err and tostring(err):match('ENOENT') then
			return {}
		end
		error(('Could not read %s: %s'):format(settingsPath, tostring(err or 'unknown error')))
	end

	local ok, channels = pcall(json.decode, contents)
	if not ok or type(channels) ~= 'table' then
		error(('Could not decode %s as a JSON object'):format(settingsPath))
	end
	for serverId, channelId in pairs(channels) do
		if type(serverId) ~= 'string' or type(channelId) ~= 'string' then
			error(('%s must map server IDs to channel ID strings'):format(settingsPath))
		end
	end
	return channels
end

local welcomeChannels = loadWelcomeChannels()
local client = discordia.Client()

client:enableIntents(discordia.enums.gatewayIntent.guilds)
client:enableIntents(discordia.enums.gatewayIntent.guildMessages)
client:enableIntents(discordia.enums.gatewayIntent.messageContent)
client:enableIntents(discordia.enums.gatewayIntent.guildMembers)

local applicationCommands = {
	{name = 'help', description = 'Show BlueBot208 commands'},
	{name = 'ping', description = 'Check whether BlueBot208 is online'},
	{
		name = 'welcome',
		description = 'Configure welcome messages',
		options = {
			{
				name = 'setup',
				description = 'Choose the welcome channel for this server',
				type = optionType.subcommand,
				options = {
					{name = 'channel', description = 'Text channel for welcome messages', type = optionType.channel, required = true, channel_types = {0, 5}},
				},
			},
		},
	},
	{
		name = 'kick',
		description = 'Kick a member from this server',
		options = {
			{name = 'member', description = 'Member to kick', type = optionType.user, required = true},
			{name = 'reason', description = 'Reason for the kick', type = optionType.string},
		},
	},
	{
		name = 'ban',
		description = 'Ban a member from this server',
		options = {
			{name = 'member', description = 'Member to ban', type = optionType.user, required = true},
			{name = 'reason', description = 'Reason for the ban', type = optionType.string},
		},
	},
	{
		name = 'clear',
		description = 'Delete recent messages from this channel',
		options = {
			{name = 'amount', description = 'Number of messages to delete (1-100)', type = optionType.integer, required = true, min_value = 1, max_value = 100},
		},
	},
}

local function logError(context, err)
	print(('BlueBot208: %s: %s'):format(context, tostring(err or 'unknown error')))
end

local function reply(interaction, content, ephemeral)
	local sent, err = interaction:reply(content, ephemeral)
	if not sent then
		logError('could not reply to an interaction', err)
	end
end

local function sendMessage(channel, content)
	local sent, err = channel:send(content)
	if not sent then
		logError('could not send a message', err)
	end
end

local function saveWelcomeChannel(serverId, channelId)
	local updatedChannels = {}
	for id, savedChannelId in pairs(welcomeChannels) do
		updatedChannels[id] = savedChannelId
	end
	updatedChannels[serverId] = channelId

	local success, err = fs.writeFileSync(settingsPath, json.encode(updatedChannels))
	if not success then
		return false, err
	end
	welcomeChannels = updatedChannels
	return true
end

local function normalize(value)
	return string.lower(value):gsub('[^%w]+', ' ')
end

local normalizedBlockedWords = {}
for _, word in ipairs(blockedWords) do
	local normalized = normalize(word):gsub('^%s+', ''):gsub('%s+$', '')
	if normalized ~= '' then
		table.insert(normalizedBlockedWords, ' ' .. normalized .. ' ')
	end
end

local function containsBlockedWord(content)
	local normalizedContent = ' ' .. normalize(content) .. ' '
	for _, word in ipairs(normalizedBlockedWords) do
		if normalizedContent:find(word, 1, true) then
			return true
		end
	end
	return false
end

local function hasPermission(interaction, permission)
	if not interaction.member or not interaction.member:hasPermission(interaction.channel, permission) then
		reply(interaction, 'You do not have permission to use that command.', true)
		return false
	end
	return true
end

local function hasMessagePermission(message, permission)
	if not message.member or not message.member:hasPermission(message.channel, permission) then
		sendMessage(message.channel, 'You do not have permission to use that command.')
		return false
	end
	return true
end

local function reportAction(interaction, success, err, successText)
	if not success then
		logError('moderation action failed', err)
		reply(interaction, 'That action failed. Check the bot permissions and role order.', true)
		return
	end
	reply(interaction, successText, true)
end

local function reportMessageAction(message, success, err, successText)
	if not success then
		logError('moderation action failed', err)
		sendMessage(message.channel, 'That action failed. Check the bot permissions and role order.')
		return
	end
	sendMessage(message.channel, successText)
end

local function getOption(options, name)
	for _, option in ipairs(options or {}) do
		if option.name == name then
			return option.value
		end
	end
	return nil
end

local function getSubcommandOptions(options, name)
	for _, option in ipairs(options or {}) do
		if option.name == name and option.type == optionType.subcommand then
			return option.options or {}
		end
	end
	return nil
end

local function getTargetAndReason(args)
	local targetId = args:match('^<@!?([0-9]+)>') or args:match('^([0-9]+)')
	if not targetId then
		return nil, nil
	end
	local reason = args:gsub('^<@!?[0-9]+>%s*', '')
	if reason == args then
		reason = args:gsub('^[0-9]+%s*', '')
	end
	if reason == '' then
		reason = 'No reason provided'
	end
	return targetId, reason
end

local function clearMessages(channel, amount)
	local messages, fetchError = channel:getMessages(amount)
	if not messages then
		return false, nil, fetchError
	end

	local messageIds = {}
	for recentMessage in messages:iter() do
		table.insert(messageIds, recentMessage.id)
	end
	if #messageIds == 0 then
		return true, 0
	end

	local success, err = channel:bulkDelete(messageIds)
	return success, #messageIds, err
end

local function registerApplicationCommands()
	local endpoint = '/applications/' .. client.user.id .. '/commands'
	if guildId and guildId ~= '' then
		endpoint = '/applications/' .. client.user.id .. '/guilds/' .. guildId .. '/commands'
	end

	local registered, err = client._api:request('PUT', endpoint, applicationCommands)
	if not registered then
		logError('could not register slash commands', err)
		return
	end
	print('BlueBot208 slash commands registered.')
end

client:on('ready', function()
	print(('BlueBot208 is online as %s'):format(client.user.username))
	if not welcomeChannelId or welcomeChannelId == '' then
		print('WELCOME_CHANNEL_ID is not set; use `/welcome setup` to configure a server.')
	end
	registerApplicationCommands()
end)

client:on('guildMemberAdd', function(member)
	local channelId = welcomeChannels[member.guild.id] or welcomeChannelId
	if not channelId or channelId == '' then
		return
	end

	local channel = member.guild:getChannel(channelId)
	if not channel then
		logError('welcome channel is missing from the joining member\'s server')
		return
	end

	sendMessage(channel, ('Welcome <@%s> to the server!'):format(member.id))
end)

client:on('messageCreate', function(message)
	if message.author.bot or not message.guild then
		return
	end

	if not (message.member and message.member:hasPermission(message.channel, 'manageMessages')) and containsBlockedWord(message.content or '') then
		local deleted, err = message:delete()
		if not deleted then
			logError('could not delete a blocked-word message', err)
			return
		end
		sendMessage(message.channel, 'Please keep the language appropriate.')
		return
	end

	local command, args = (message.content or ''):match('^' .. prefix .. '([%w]+)%s*(.*)$')
	if not command then
		return
	end
	command = string.lower(command)

	if command == 'help' then
		sendMessage(message.channel, 'Commands: `/kick`, `/ban`, `/clear`, `/welcome setup`, `/ping`, `/help` (also available with the `!` prefix).')
	elseif command == 'ping' then
		sendMessage(message.channel, 'Pong!')
	elseif command == 'kick' or command == 'ban' then
		local permission = command == 'kick' and 'kickMembers' or 'banMembers'
		if not hasMessagePermission(message, permission) then
			return
		end
		local targetId, reason = getTargetAndReason(args)
		if not targetId then
			sendMessage(message.channel, ('Usage: `!%s @member [reason]`'):format(command))
			return
		end
		local success, err
		if command == 'kick' then
			success, err = message.guild:kickUser(targetId, reason)
			reportMessageAction(message, success, err, 'Member kicked.')
		else
			success, err = message.guild:banUser(targetId, reason)
			reportMessageAction(message, success, err, 'Member banned.')
		end
	elseif command == 'clear' then
		if not hasMessagePermission(message, 'manageMessages') then
			return
		end
		local amount = tonumber(args)
		if not amount or amount < 1 or amount > 100 or amount % 1 ~= 0 then
			sendMessage(message.channel, 'Usage: `!clear <1-100>`')
			return
		end
		local success, count, err = clearMessages(message.channel, amount)
		if count == nil then
			logError('could not fetch messages to clear', err)
			sendMessage(message.channel, 'Could not fetch messages to clear.')
		elseif count == 0 then
			sendMessage(message.channel, 'There are no recent messages to clear.')
		else
			reportMessageAction(message, success, err, ('Deleted %d recent message(s).'):format(count))
		end
	end
end)

client:on('interactionCreate', function(interaction)
	if interaction.type ~= discordia.enums.interactionType.applicationCommand or not interaction.data then
		return
	end

	local command = interaction.data.name
	local options = interaction.data.options or {}
	if command == 'help' then
		reply(interaction, 'Commands: `/kick`, `/ban`, `/clear`, `/welcome setup`, `/ping`, `/help`.', true)
		return
	elseif command == 'ping' then
		reply(interaction, 'Pong!', true)
		return
	end
	if not interaction.guild then
		reply(interaction, 'This command can only be used in a server.', true)
		return
	end

	if command == 'welcome' then
		if not hasPermission(interaction, 'manageGuild') then
			return
		end
		local setupOptions = getSubcommandOptions(options, 'setup')
		local channelId = setupOptions and getOption(setupOptions, 'channel')
		local channel = channelId and interaction.guild:getChannel(channelId)
		if not channel or (channel.type ~= 0 and channel.type ~= 5) then
			reply(interaction, 'Choose a text or announcement channel in this server.', true)
			return
		end

		local saved, err = saveWelcomeChannel(interaction.guild.id, channel.id)
		if not saved then
			logError('could not save the welcome channel', err)
			reply(interaction, 'Could not save the welcome channel. Check that the bot can write its configuration file.', true)
			return
		end
		reply(interaction, ('Welcome messages are now set to %s. New members will be mentioned there.'):format(channel.mentionString), true)
	elseif command == 'kick' or command == 'ban' then
		local permission = command == 'kick' and 'kickMembers' or 'banMembers'
		if not hasPermission(interaction, permission) then
			return
		end
		local memberId = getOption(options, 'member')
		if not memberId then
			reply(interaction, 'Choose a member to moderate.', true)
			return
		end
		local reason = getOption(options, 'reason') or 'No reason provided'
		local success, err
		if command == 'kick' then
			success, err = interaction.guild:kickUser(memberId, reason)
			reportAction(interaction, success, err, 'Member kicked.')
		else
			success, err = interaction.guild:banUser(memberId, reason)
			reportAction(interaction, success, err, 'Member banned.')
		end
	elseif command == 'clear' then
		if not hasPermission(interaction, 'manageMessages') then
			return
		end
		local amount = getOption(options, 'amount')
		if type(amount) ~= 'number' or amount < 1 or amount > 100 or amount % 1 ~= 0 then
			reply(interaction, 'Choose a number from 1 to 100.', true)
			return
		end
		local success, count, err = clearMessages(interaction.channel, amount)
		if count == nil then
			logError('could not fetch messages to clear', err)
			reply(interaction, 'Could not fetch messages to clear.', true)
		elseif count == 0 then
			reply(interaction, 'There are no recent messages to clear.', true)
		else
			reportAction(interaction, success, err, ('Deleted %d recent message(s).'):format(count))
		end
	end
end)

client:run('Bot ' .. token)
