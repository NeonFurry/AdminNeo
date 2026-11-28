-- ======================================================================
--  AdminNeo — игроки
--  Наказания, персональный доступ, предпочтения и теги.
--
--  Разделы: sv_punishments, sv_chattags, sv_access, sv_userprefs
-- ======================================================================

-- --------------------------------------------------------------------
--  sv_punishments.lua — баны, мут, гаг
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.Muted = AdminNeo.Muted or {}
AdminNeo.Gagged = AdminNeo.Gagged or {}
AdminNeo.ChatProcessed = AdminNeo.ChatProcessed or {}

local C = AdminNeo.Config

function AdminNeo.BanMessage(record)
	if not istable(record) then return "Забанен." end

	local duration = "навсегда"
	if record.expires > 0 then
		duration = "до " .. AdminNeo.FormatTime(record.expires)
	end

	local reason = record.reason ~= "" and record.reason or "не указана"

	return string.format("Забанен (%s). Причина: %s", duration, reason)
end

function AdminNeo.CheckBan(steamidRaw, ply)
	local raw = tostring(steamidRaw or "")
	local steamid64 = AdminNeo.IsSteamID64(raw) and raw or util.SteamIDTo64(raw)
	if not steamid64 or steamid64 == "0" then return false end

	local ban = AdminNeo.GetActiveBan(steamid64)
	if not ban then return false end

	local message = AdminNeo.BanMessage(ban)

	if IsValid(ply) then
		ply:Kick(message)
		return true
	end

	pcall(game.KickID, steamidRaw, message)
	return true
end

function AdminNeo.SetMute(target, state)
	if not IsValid(target) then return false end
	if not isfunction(target.SetMuted) then return false end

	local steamid = target:SteamID64()

	if state then
		AdminNeo.Muted[steamid] = true
	else
		AdminNeo.Muted[steamid] = nil
	end

	return pcall(function()
		target:SetMuted(state and true or false)
	end)
end

function AdminNeo.IsMuted(target)
	if not IsValid(target) then return false end
	return AdminNeo.Muted[target:SteamID64()] == true
end

function AdminNeo.SetGag(target, state)
	if not IsValid(target) then return false end

	local steamid = target:SteamID64()

	if state then
		AdminNeo.Gagged[steamid] = true
	else
		AdminNeo.Gagged[steamid] = nil
	end

	return true
end

function AdminNeo.IsGagged(target)
	if not IsValid(target) then return false end
	return AdminNeo.Gagged[target:SteamID64()] == true
end

function AdminNeo.ForgetRuntimeState(ply)
	if not IsValid(ply) then return end

	local steamid = ply:SteamID64()
	AdminNeo.Muted[steamid] = nil
	AdminNeo.Gagged[steamid] = nil
	AdminNeo.ChatProcessed[steamid] = nil
end

function AdminNeo.ReapplyRuntimeState(ply)
	if not IsValid(ply) then return end

	if AdminNeo.Muted[ply:SteamID64()] then
		pcall(function()
			ply:SetMuted(true)
		end)
	end
end

function AdminNeo.ChatProcessedInit()
	AdminNeo.ChatProcessed = AdminNeo.ChatProcessed or {}
end

-- --------------------------------------------------------------------
--  sv_chattags.lua — теги в чате
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_ChatTags")
util.AddNetworkString("AdminNeo_ChatLine")

function AdminNeo.SendTaggedChat(ply, text, teamOnly)
	if not IsValid(ply) or type(text) ~= "string" then return false end
	if AdminNeo.EasyChatActive then return false end
	if not AdminNeo.ChatPrefix or not AdminNeo.ChatPrefix(ply) then return false end

	local group = AdminNeo.GetGroup(ply)
	if not group then return false end

	text = AdminNeo.CleanText(text, 200)
	if text == "" then return false end

	local recipients = nil

	if teamOnly then
		recipients = {}

		for _, target in ipairs(player.GetAll()) do
			if IsValid(target) and target:Team() == ply:Team() then
				recipients[#recipients + 1] = target
			end
		end

		if #recipients == 0 then return false end
	end

	local color = group.color or Color(200, 200, 200)

	net.Start("AdminNeo_ChatLine")
		net.WriteString(group.title or ply:Nick())
		net.WriteColor(color)
		net.WriteString(ply:Nick())
		net.WriteString(text)

	if recipients then
		net.Send(recipients)
	else
		net.Broadcast()
	end

	return true
end

local function collect()
	local map = {}

	if not C.ChatTags then return map end

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and AdminNeo.ChatPrefix then
			local tag = AdminNeo.ChatPrefix(ply)

			if tag then
				map[ply:SteamID64()] = tag
			end
		end
	end

	return map
end

function AdminNeo.BroadcastChatTags()
	local encoded = util.TableToJSON(collect()) or "{}"

	net.Start("AdminNeo_ChatTags")
		net.WriteString(encoded)
	net.Broadcast()
end

hook.Add("PlayerInitialSpawn", "AdminNeo_ChatTagsJoin", function()
	timer.Simple(2, AdminNeo.BroadcastChatTags)
end)

hook.Add("PlayerDisconnected", "AdminNeo_ChatTagsLeave", function()
	timer.Simple(1, AdminNeo.BroadcastChatTags)
end)

timer.Create("AdminNeo_ChatTagsSync", 15, 0, function()
	if #player.GetAll() > 0 then
		AdminNeo.BroadcastChatTags()
	end
end)

-- --------------------------------------------------------------------
--  sv_access.lua — персональные allow/deny (!allow, !deny)
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.UserAccess = AdminNeo.UserAccess or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_UserAccess")

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

function AdminNeo.IsKnownPermission(perm)
	perm = tostring(perm or "")
	if perm == "*" then return true end
	if perm == "" then return false end

	for _, command in pairs(AdminNeo.Commands or {}) do
		if command.permission == perm then return true end
	end

	for _, group in pairs(AdminNeo.Groups or {}) do
		if group.resolved and group.resolved[perm] then return true end
		if group.resolvedDenies and group.resolvedDenies[perm] then return true end
	end

	return false
end

local function sanitizeList(list)
	local out = {}
	local seen = {}

	if not istable(list) then return out end

	for _, perm in ipairs(list) do
		perm = string.lower(tostring(perm))

		if AdminNeo.IsKnownPermission(perm) and not seen[perm] then
			seen[perm] = true
			out[#out + 1] = perm
		end
	end

	table.sort(out)
	return out
end

local function toSet(list)
	local set = {}

	for _, perm in ipairs(list or {}) do
		set[perm] = true
	end

	return set
end

function AdminNeo.LoadUserAccess()
	AdminNeo.UserAccess = {}

	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.access)
	if not istable(data) then return 0 end

	for steamid, record in pairs(data) do
		if istable(record) then
			AdminNeo.UserAccess[tostring(steamid)] = {
				name = tostring(record.name or ""),
				allow = toSet(sanitizeList(record.allow)),
				deny = toSet(sanitizeList(record.deny)),
			}
		end
	end

	return table.Count(AdminNeo.UserAccess)
end

function AdminNeo.UserAccessList(steamid, kind)
	local record = AdminNeo.UserAccess[steamid]
	if not record then return {} end

	local list = {}

	for perm in pairs(record[kind] or {}) do
		list[#list + 1] = perm
	end

	table.sort(list)
	return list
end

function AdminNeo.SaveUserAccess()
	local out = {}

	for steamid, record in pairs(AdminNeo.UserAccess) do
		out[steamid] = {
			name = record.name or "",
			allow = AdminNeo.UserAccessList(steamid, "allow"),
			deny = AdminNeo.UserAccessList(steamid, "deny"),
		}
	end

	AdminNeo.SaveJsonFile(AdminNeo.Storage.access, out)
end

function AdminNeo.SetUserAccess(steamid, name, allowList, denyList)
	steamid = tostring(steamid or "")
	if steamid == "" then return false end

	allowList = sanitizeList(allowList)
	denyList = sanitizeList(denyList)

	if #allowList == 0 and #denyList == 0 then
		AdminNeo.UserAccess[steamid] = nil
	else
		AdminNeo.UserAccess[steamid] = {
			name = AdminNeo.CleanText(name or "", 64),
			allow = toSet(allowList),
			deny = toSet(denyList),
		}
	end

	AdminNeo.SaveUserAccess()
	return true
end

local function nameForSteamID(steamid)
	for _, target in ipairs(player.GetAll()) do
		if target:SteamID64() == steamid then
			return target:Nick()
		end
	end

	local record = AdminNeo.PlayerGroups and AdminNeo.PlayerGroups[steamid]
	if record and record.name and record.name ~= "" then
		return record.name
	end

	local access = AdminNeo.UserAccess[steamid]
	return access and access.name or ""
end

local function resolveTarget(ply, argsString)
	local first = string.match(string.Trim(argsString or ""), "^(%S+)")

	if not first then
		return nil, nil, nil, "укажите игрока или SteamID"
	end

	local steamid = AdminNeo.NormalizeSteamID(first)
	if steamid then
		local rest = string.Trim(string.sub(string.Trim(argsString), #first + 1))
		return steamid, nameForSteamID(steamid), rest, nil
	end

	local target, rest, err = AdminNeo.ParseSingleTarget(ply, argsString)
	if not target then
		return nil, nil, nil, err
	end

	return target:SteamID64(), target:Nick(), rest, nil
end

local function parsePermissions(text)
	local list = {}
	local unknown = {}

	for token in string.gmatch(string.lower(text or ""), "%S+") do
		if AdminNeo.IsKnownPermission(token) then
			list[#list + 1] = token
		else
			unknown[#unknown + 1] = token
		end
	end

	return list, unknown
end

local function canEditGroup(ply, group)
	if not IsValid(ply) then return true end
	if AdminNeo.IsOwner(ply) then return true end
	return group.level < AdminNeo.GetLevel(ply)
end

local function changeUserAccess(ply, args, kind)
	local steamid, name, rest, err = resolveTarget(ply, args)
	if not steamid then
		return fail(ply, err or "игрок не найден")
	end

	local perms, unknown = parsePermissions(rest)

	if #unknown > 0 then
		return fail(ply, "неизвестные права: " .. table.concat(unknown, ", "))
	end
	if #perms == 0 then
		return fail(ply, "укажите право, например kick или *")
	end

	local allow = AdminNeo.UserAccessList(steamid, "allow")
	local deny = AdminNeo.UserAccessList(steamid, "deny")
	local allowSet = toSet(allow)
	local denySet = toSet(deny)

	for _, perm in ipairs(perms) do
		if kind == "allow" then
			allowSet[perm] = true
			denySet[perm] = nil
		else
			denySet[perm] = true
			allowSet[perm] = nil
		end
	end

	local newAllow, newDeny = {}, {}

	for perm in pairs(allowSet) do newAllow[#newAllow + 1] = perm end
	for perm in pairs(denySet) do newDeny[#newDeny + 1] = perm end

	AdminNeo.SetUserAccess(steamid, name, newAllow, newDeny)
	AdminNeo.Log(kind == "allow" and "разрешение игроку" or "запрет игроку", ply, nil,
		string.format("%s | %s", steamid, table.concat(perms, ", ")))

	done(ply, string.format("%s: %s %s", name ~= "" and name or steamid,
		kind == "allow" and "разрешено" or "запрещено", table.concat(perms, ", ")))
end

local function changeGroupAccess(ply, args, kind)
	local groupName, rest = string.match(string.Trim(args or ""), "^(%S+)%s*(.*)$")

	if not groupName then
		return fail(ply, "укажите группу и право: !" .. (kind == "allow" and "groupallow" or "groupdeny") .. " admin kick")
	end

	local group = AdminNeo.Groups[string.lower(groupName)]
	if not group then
		return fail(ply, "нет такой группы: " .. groupName)
	end

	if not canEditGroup(ply, group) then
		return fail(ply, "нельзя менять группу своего уровня или выше")
	end

	local perms, unknown = parsePermissions(rest)

	if #unknown > 0 then
		return fail(ply, "неизвестные права: " .. table.concat(unknown, ", "))
	end
	if #perms == 0 then
		return fail(ply, "укажите право, например kick или *")
	end

	local allowSet = toSet(group.perms or {})
	local denySet = toSet(group.denies or {})

	for _, perm in ipairs(perms) do
		if kind == "allow" then
			allowSet[perm] = true
			denySet[perm] = nil
		else
			denySet[perm] = true
			allowSet[perm] = nil
		end
	end

	local newAllow, newDeny = {}, {}

	for perm in pairs(allowSet) do newAllow[#newAllow + 1] = perm end
	for perm in pairs(denySet) do newDeny[#newDeny + 1] = perm end

	table.sort(newAllow)
	table.sort(newDeny)

	AdminNeo.SaveGroupDefinition(group.name, { perms = newAllow, denies = newDeny })
	AdminNeo.Log(kind == "allow" and "разрешение группе" or "запрет группе", ply, nil,
		string.format("%s | %s", group.name, table.concat(perms, ", ")))

	done(ply, string.format("%s: %s %s", group.title,
		kind == "allow" and "разрешено" or "запрещено", table.concat(perms, ", ")))

	if IsValid(ply) then
		AdminNeo.SendMenuData(ply)
	end
end

AdminNeo.RegisterCommand({
	name = "userallow",
	permission = "userallow",
	minLevel = 90,
	usage = "<игрок|steamid> <право> [право...]",
	desc = "Разрешить игроку право сверх его группы",
	fn = function(ply, args)
		changeUserAccess(ply, args, "allow")
	end,
})

AdminNeo.RegisterCommand({
	name = "userdeny",
	permission = "userdeny",
	minLevel = 90,
	usage = "<игрок|steamid> <право> [право...]",
	desc = "Запретить игроку право",
	fn = function(ply, args)
		changeUserAccess(ply, args, "deny")
	end,
})

AdminNeo.RegisterCommand({
	name = "useraccess",
	permission = "userallow",
	minLevel = 90,
	usage = "<игрок|steamid>",
	desc = "Показать личные права игрока",
	fn = function(ply, args)
		local steamid, name, _, err = resolveTarget(ply, args)
		if not steamid then return fail(ply, err or "игрок не найден") end

		local allow = AdminNeo.UserAccessList(steamid, "allow")
		local deny = AdminNeo.UserAccessList(steamid, "deny")

		AdminNeo.Notify(ply, string.format("Права %s (%s)\nРазрешено: %s\nЗапрещено: %s",
			name ~= "" and name or steamid,
			steamid,
			#allow > 0 and table.concat(allow, ", ") or "—",
			#deny > 0 and table.concat(deny, ", ") or "—"
		), C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "groupallow",
	permission = "groups",
	usage = "<группа> <право> [право...]",
	desc = "Разрешить группе право",
	fn = function(ply, args)
		changeGroupAccess(ply, args, "allow")
	end,
})

AdminNeo.RegisterCommand({
	name = "groupdeny",
	permission = "groups",
	usage = "<группа> <право> [право...]",
	desc = "Запретить группе право (перекрывает наследование)",
	fn = function(ply, args)
		changeGroupAccess(ply, args, "deny")
	end,
})

net.Receive("AdminNeo_UserAccess", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.CanUse(ply, "userallow", 90) then
		return fail(ply, "Недостаточно прав для изменения прав игрока.")
	end

	local raw = net.ReadString()
	if #raw > 6000 then return end

	local payload = util.JSONToTable(raw or "")
	if not istable(payload) then return end

	local steamid = tostring(payload.steamid or "")
	if not AdminNeo.IsSteamID64(steamid) then return end

	local allow = sanitizeList(payload.allow)
	local deny = sanitizeList(payload.deny)

	AdminNeo.SetUserAccess(steamid, nameForSteamID(steamid), allow, deny)
	AdminNeo.Log("права игрока", ply, nil,
		string.format("%s | +%d -%d", steamid, #allow, #deny))

	done(ply, "Права игрока обновлены.")
	AdminNeo.SendMenuData(ply)
end)

-- --------------------------------------------------------------------
--  sv_userprefs.lua — предпочтения игроков
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

util.AddNetworkString("AdminNeo_Prefs")

local DEFAULTS = {
	motdOnJoin = true,
	chatTags = true,
}

AdminNeo.UserPrefs = AdminNeo.UserPrefs or {}
AdminNeo.PrefDefaults = DEFAULTS

function AdminNeo.LoadUserPrefs()
	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.userprefs)

	AdminNeo.UserPrefs = istable(data) and data or {}

	for steamid, prefs in pairs(AdminNeo.UserPrefs) do
		if not istable(prefs) then
			AdminNeo.UserPrefs[steamid] = nil
		end
	end
end

function AdminNeo.SaveUserPrefs()
	AdminNeo.SaveJsonFile(AdminNeo.Storage.userprefs, AdminNeo.UserPrefs)
end

function AdminNeo.Prefs(ply)
	local prefs = {}

	for key, value in pairs(DEFAULTS) do
		prefs[key] = value
	end

	if not IsValid(ply) then return prefs end

	local saved = AdminNeo.UserPrefs[ply:SteamID64()]

	if istable(saved) then
		for key, value in pairs(saved) do
			if DEFAULTS[key] ~= nil then
				prefs[key] = value and true or false
			end
		end
	end

	return prefs
end

function AdminNeo.Pref(ply, key, fallback)
	if DEFAULTS[key] == nil then return fallback end

	local prefs = AdminNeo.Prefs(ply)

	if prefs[key] ~= nil then return prefs[key] end

	return fallback
end

function AdminNeo.SetPref(ply, key, value)
	if not IsValid(ply) or DEFAULTS[key] == nil then return false end

	local steamid = ply:SteamID64()

	AdminNeo.UserPrefs[steamid] = AdminNeo.UserPrefs[steamid] or {}
	AdminNeo.UserPrefs[steamid][key] = value and true or false

	AdminNeo.SaveUserPrefs()

	return true
end

net.Receive("AdminNeo_Prefs", function(_, ply)
	if not IsValid(ply) then return end

	local key = net.ReadString()
	local value = net.ReadUInt(1) == 1

	if key == "" or #key > 32 then return end
	if not AdminNeo.SetPref(ply, key, value) then return end

	AdminNeo.SendMenuData(ply)
end)
