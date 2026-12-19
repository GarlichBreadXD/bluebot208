local discordia = require('discordia')
require('discordia-interactions')

local blockedWords = require('./blocked_words')
local token = os.getenv('DISCORD_TOKEN')
if not token or token == '' then
	error('DISCORD_TOKEN is required')
end

local welcomeChannelId = os.getenv('WELCOME_CHANNEL_ID')
local guildId = os.getenv('GUILD_ID')
local client = discordia.Client()
local optionType = {
	string = 3,
	integer = 4,
	user = 6,
}

client:enableIntents(discordia.enums.gatewayIntent.guilds)
client:enableIntents(discordia.enums.gatewayIntent.guildMessages)
client:enableIntents(discordia.enums.gatewayIntent.messageContent)
client:enableIntents(discordia.enums.gatewayIntent.guildMembers)

local applicationCommands = {
	{
		name = 'help',
		description = 'Show BlueBot208 commands',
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

local function reportAction(interaction, success, err, successText)
	if not success then
		logError('moderation action failed', err)
		reply(interaction, 'That action failed. Check the bot permissions and role order.', true)
		return
	end
	reply(interaction, successText, true)
end

local function getOption(options, name)
	for _, option in ipairs(options or {}) do
		if option.name == name then
			return option.value
		end
	end
	return nil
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
		print('WELCOME_CHANNEL_ID is not set; welcome messages are disabled.')
	end
	registerApplicationCommands()
end)

client:on('guildMemberAdd', function(member)
	if not welcomeChannelId or welcomeChannelId == '' then
		return
	end

	local channel = member.guild:getChannel(welcomeChannelId)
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
	end
end)

client:on('interactionCreate', function(interaction)
	if interaction.type ~= discordia.enums.interactionType.applicationCommand or not interaction.data then
		return
	end

	local command = interaction.data.name
	local options = interaction.data.options or {}
	if command == 'help' then
		reply(interaction, 'Commands: `/kick`, `/ban`, `/clear`, `/help`.', true)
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

		local messages, fetchError = interaction.channel:getMessages(amount)
		if not messages then
			logError('could not fetch messages to clear', fetchError)
			reply(interaction, 'Could not fetch messages to clear.', true)
			return
		end
		local messageIds = {}
		for recentMessage in messages:iter() do
			table.insert(messageIds, recentMessage.id)
		end
		if #messageIds == 0 then
			reply(interaction, 'There are no recent messages to clear.', true)
			return
		end

		local success, err = interaction.channel:bulkDelete(messageIds)
		reportAction(interaction, success, err, ('Deleted %d recent message(s).'):format(#messageIds))
	end
end)

client:run('Bot ' .. token)
