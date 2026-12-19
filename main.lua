local discordia = require('discordia')
local blockedWords = require('./blocked_words')

local token = os.getenv('DISCORD_TOKEN')
if not token or token == '' then
	error('DISCORD_TOKEN is required')
end

local welcomeChannelId = os.getenv('WELCOME_CHANNEL_ID')
local prefix = '!'
local client = discordia.Client()
local intents = discordia.enums.gatewayIntent

client:enableIntents(intents.guilds)
client:enableIntents(intents.guildMessages)
client:enableIntents(intents.messageContent)
client:enableIntents(intents.guildMembers)

local function logError(context, err)
	print(('BlueBot208: %s: %s'):format(context, tostring(err or 'unknown error')))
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

local function hasPermission(message, permission)
	if not message.member or not message.member:hasPermission(permission) then
		sendMessage(message.channel, 'You do not have permission to use that command.')
		return false
	end
	return true
end

local function reportAction(message, success, err, successText)
	if not success then
		logError('moderation action failed', err)
		sendMessage(message.channel, 'That action failed. Check the bot permissions and role order.')
		return
	end
	sendMessage(message.channel, successText)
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

client:on('ready', function()
	print(('BlueBot208 is online as %s'):format(client.user.username))
	if not welcomeChannelId or welcomeChannelId == '' then
		print('WELCOME_CHANNEL_ID is not set; welcome messages are disabled.')
	end
end)

client:on('guildMemberAdd', function(member)
	if not welcomeChannelId or welcomeChannelId == '' then
		return
	end

	local channel = client:getChannel(welcomeChannelId)
	if not channel or not channel.guild or channel.guild.id ~= member.guild.id then
		logError('welcome channel is missing or is not in the joining member\'s server')
		return
	end

	sendMessage(channel, ('Welcome <@%s> to the server!'):format(member.id))
end)

client:on('messageCreate', function(message)
	if message.author.bot or not message.guild then
		return
	end

	if not (message.member and message.member:hasPermission('manageMessages')) and containsBlockedWord(message.content or '') then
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
		sendMessage(message.channel, 'Commands: `!kick @member [reason]`, `!ban @member [reason]`, `!clear <1-100>`, `!help`.')
	elseif command == 'kick' then
		if not hasPermission(message, 'kickMembers') then
			return
		end
		local targetId, reason = getTargetAndReason(args)
		if not targetId then
			sendMessage(message.channel, 'Usage: `!kick @member [reason]`')
			return
		end
		local success, err = message.guild:kickUser(targetId, reason)
		reportAction(message, success, err, 'Member kicked.')
	elseif command == 'ban' then
		if not hasPermission(message, 'banMembers') then
			return
		end
		local targetId, reason = getTargetAndReason(args)
		if not targetId then
			sendMessage(message.channel, 'Usage: `!ban @member [reason]`')
			return
		end
		local success, err = message.guild:banUser(targetId, reason)
		reportAction(message, success, err, 'Member banned.')
	elseif command == 'clear' then
		if not hasPermission(message, 'manageMessages') then
			return
		end
		local amount = tonumber(args)
		if not amount or amount < 1 or amount > 100 or amount % 1 ~= 0 then
			sendMessage(message.channel, 'Usage: `!clear <1-100>`')
			return
		end

		local messages, fetchError = message.channel:getMessages(amount)
		if not messages then
			logError('could not fetch messages to clear', fetchError)
			sendMessage(message.channel, 'Could not fetch messages to clear.')
			return
		end
		local messageIds = {}
		for recentMessage in messages:iter() do
			table.insert(messageIds, recentMessage.id)
		end
		if #messageIds == 0 then
			sendMessage(message.channel, 'There are no recent messages to clear.')
			return
		end

		local success, err = message.channel:bulkDelete(messageIds)
		reportAction(message, success, err, ('Deleted %d recent message(s).'):format(#messageIds))
	end
end)

client:run('Bot ' .. token)
