AdminNeo = AdminNeo or {}
local C = AdminNeo.Config

AdminNeo.ChatProcessed = AdminNeo.ChatProcessed or {}

function AdminNeo.ChatPrefix(ply)
	if not C.ChatTags or not IsValid(ply) then return nil end
	if AdminNeo.Pref and not AdminNeo.Pref(ply, "chatTags", true) then return nil end

	local group = AdminNeo.GetGroup(ply)
	if not group or group.level <= 0 then return nil end

	return string.format("[%s]", group.title)
end

local function isCommandText(text)
	if type(text) ~= "string" or text == "" then return false end
	local first = string.sub(text, 1, 1)

	for _, prefix in ipairs(C.ChatCommandPrefixes or { "!", "/" }) do
		if prefix ~= "" and first == string.sub(prefix, 1, 1) then return true end
	end

	return false
end

local function rememberChat(ply, text, now)
	local steamid = ply:SteamID64()
	AdminNeo.ChatProcessed[steamid] = { text = text, time = now }
end

function AdminNeo.TryProcessChat(ply, text, source)
	if not IsValid(ply) or type(text) ~= "string" then return false end

	local steamid = ply:SteamID64()
	local now = CurTime()
	local last = AdminNeo.ChatProcessed[steamid]
	local duplicate = last and last.text == text and (now - last.time) < 0.25

	if string.sub(text, 1, 1) == "@" then
		if duplicate then return true end

		rememberChat(ply, text, now)

		if AdminNeo.HandleAdminChat then
			AdminNeo.HandleAdminChat(ply, text)
		end

		return true
	end

	if not isCommandText(text) then return false end
	if duplicate then return true end

	rememberChat(ply, text, now)
	AdminNeo.HandleChatCommand(ply, string.sub(text, 2))

	return true
end

hook.Add("PlayerSay", "AdminNeo_Chat", function(ply, text, teamOnly)
	if not IsValid(ply) then return end

	if AdminNeo.TryProcessChat(ply, text, "say") then
		if C.HideChatCommands == false then return end
		return ""
	end

	if AdminNeo.IsGagged(ply) then
		AdminNeo.Notify(ply, "Вам заблокирован чат (gag).", C.ErrorColor)
		return ""
	end

	if AdminNeo.SendTaggedChat and AdminNeo.SendTaggedChat(ply, text, teamOnly) then
		return ""
	end

	return text
end)

hook.Add("PlayerConnect", "AdminNeo_BanCheck", function(name, ip, steamid)
	AdminNeo.CheckBan(steamid)
end)

hook.Add("PlayerInitialSpawn", "AdminNeo_Join", function(ply)
	timer.Simple(1, function()
		if not IsValid(ply) then return end

		if AdminNeo.CheckBan(ply:SteamID64(), ply) then return end

		AdminNeo.LogConnect(ply)
		AdminNeo.ReapplyRuntimeState(ply)

		if AdminNeo.SyncUsergroup then
			AdminNeo.SyncUsergroup(ply)
		end
	end)
end)

hook.Add("PlayerDisconnected", "AdminNeo_Leave", function(ply)
	AdminNeo.ForgetRuntimeState(ply)
end)

for name in pairs(AdminNeo.Commands) do
	concommand.Add("adminneo_" .. name, function(ply, command, args)
		AdminNeo.RunCommand(ply, name, table.concat(args, " "), "console")
	end)
end

concommand.Add("adminneo", function(ply, command, args)
	local sub = args[1]

	if not sub then
		AdminNeo.RunCommand(ply, "anmenu", "", "console")
		return
	end

	table.remove(args, 1)
	AdminNeo.RunCommand(ply, sub, table.concat(args, " "), "console")
end)

AdminNeo.InitDatabase()
AdminNeo.BuildGroups()
AdminNeo.LoadLoadouts()
AdminNeo.LoadLoadoutSettings()
AdminNeo.LoadAdminBase()
AdminNeo.LoadTeams()
AdminNeo.LoadUserAccess()
AdminNeo.LoadJail()
AdminNeo.LoadJailZone()
AdminNeo.LoadMotd()
AdminNeo.LoadUserPrefs()
AdminNeo.RefreshTeams()
AdminNeo.PruneLogs()

MsgN(string.format("[AdminNeo] Загружено v%s: групп %d, команд %d, команд сервера %d, личных прав %d, банов %d",
	AdminNeo.Version,
	table.Count(AdminNeo.Groups),
	table.Count(AdminNeo.Commands),
	#AdminNeo.Teams,
	table.Count(AdminNeo.UserAccess),
	#AdminNeo.Bans
))
