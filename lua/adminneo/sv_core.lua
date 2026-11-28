-- ======================================================================
--  AdminNeo — ядро сервера
--  Команды, база данных, группы и права, журналы, настройки.
--
--  Разделы: sv_commands, sv_database, sv_groups, sv_logs, sv_playerlogs, sv_compat, sv_perms, sv_settings, sv_suggest
-- ======================================================================

-- --------------------------------------------------------------------
--  sv_commands.lua — реестр !команд и разбор аргументов
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.Commands = AdminNeo.Commands or {}
AdminNeo.CommandAliases = AdminNeo.CommandAliases or {}

local C = AdminNeo.Config

function AdminNeo.RegisterCommand(definition)
	if not definition or not definition.name or not definition.fn then
		MsgN("[AdminNeo] Некорректное описание команды.")
		return
	end

	local name = string.lower(definition.name)
	definition.name = name
	definition.aliases = definition.aliases or {}

	AdminNeo.Commands[name] = definition
	AdminNeo.CommandAliases[name] = name

	for _, alias in ipairs(definition.aliases) do
		AdminNeo.CommandAliases[string.lower(alias)] = name
	end
end

function AdminNeo.GetCommand(word)
	if not word or word == "" then return nil end

	local key = string.lower(word)
	local name = AdminNeo.CommandAliases[key]
	if not name then return nil end

	return AdminNeo.Commands[name]
end

function AdminNeo.SortedCommands()
	local list = {}

	for _, command in pairs(AdminNeo.Commands) do
		list[#list + 1] = command
	end

	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

function AdminNeo.AvailableCommands(ply)
	local list = {}

	for _, command in ipairs(AdminNeo.SortedCommands()) do
		local allowed = not command.permission or AdminNeo.CanUse(ply, command.permission, command.minLevel)

		if allowed and command.visible then
			allowed = command.visible(ply) and true or false
		end

		if allowed then
			list[#list + 1] = command
		end
	end

	return list
end

function AdminNeo.RunCommand(ply, word, argsString, source)
	local command = AdminNeo.GetCommand(word)

	if not command then
		AdminNeo.Notify(ply, "Неизвестная команда «" .. tostring(word) .. "». Меню: !ANmenu", C.ErrorColor)
		return false
	end

	if IsValid(ply) and command.permission and not AdminNeo.CanUse(ply, command.permission, command.minLevel) then
		AdminNeo.Notify(ply, "Недостаточно прав для команды «" .. command.name .. "».", C.ErrorColor)
		return false
	end

	if command.adminOnly and not IsValid(ply) then
		return false
	end

	local ok, result = pcall(command.fn, ply, argsString or "", command)

	if not ok then
		MsgN(string.format("[AdminNeo] Ошибка в команде %s: %s", command.name, tostring(result)))
		AdminNeo.Notify(ply, "Команда завершилась с ошибкой. Подробности в консоли сервера.", C.ErrorColor)
		return false
	end

	return true
end

local function nameMatches(query)
	local exact, partial = {}, {}

	for _, target in ipairs(player.GetAll()) do
		local nick = string.lower(target:Nick())

		if nick == query then
			exact[#exact + 1] = target
		elseif string.find(nick, query, 1, true) then
			partial[#partial + 1] = target
		end
	end

	if #exact > 0 then return exact end
	return partial
end

function AdminNeo.ParseTargets(actor, argsString)
	argsString = string.Trim(argsString or "")

	local tokens = {}
	for token in string.gmatch(argsString, "%S+") do
		tokens[#tokens + 1] = token
	end

	if #tokens == 0 then
		if IsValid(actor) then
			return { actor }, ""
		end

		return nil, nil, "не указана цель"
	end

	local first = tokens[1]
	local firstChar = string.sub(first, 1, 1)
	local targets = {}
	local used = 1
	local everyone = player.GetAll()

	if first == "*" then
		targets = everyone
	elseif first == "@" or first == "me" then
		if not IsValid(actor) then return nil, nil, "целью должен быть игрок" end
		targets = { actor }
	elseif firstChar == "#" then
		local query = string.lower(string.sub(first, 2))

		for _, target in ipairs(everyone) do
			if target:SteamID64() == query or string.find(string.lower(target:SteamID()), query, 1, true) then
				targets[#targets + 1] = target
			end
		end
	elseif firstChar == "$" then
		local query = string.lower(string.sub(first, 2))

		for _, target in ipairs(everyone) do
			if string.lower(AdminNeo.GetGroupName(target)) == query then
				targets[#targets + 1] = target
			end
		end
	else
		for take = 1, math.min(3, #tokens) do
			local query = string.lower(table.concat(tokens, " ", 1, take))
			local found = nameMatches(query)

			if #found > 0 then
				targets = found
				used = take
				break
			end
		end
	end

	if #targets == 0 then
		return nil, nil, "игрок не найден: " .. first
	end

	local rest = ""
	if used < #tokens then
		rest = table.concat(tokens, " ", used + 1)
	end

	return targets, rest, nil
end

function AdminNeo.HandleChatCommand(ply, body)
	body = string.Trim(body or "")
	if body == "" or not IsValid(ply) then return end

	local now = CurTime()
	local stamps = ply.AdminNeo_CommandStamps or {}
	local fresh = {}

	for _, stamp in ipairs(stamps) do
		if now - stamp <= C.CommandRateWindow then
			fresh[#fresh + 1] = stamp
		end
	end

	if #fresh >= C.CommandRateLimit then
		AdminNeo.Notify(ply, "Слишком много команд подряд, подождите пару секунд.", C.ErrorColor)
		return
	end

	fresh[#fresh + 1] = now
	ply.AdminNeo_CommandStamps = fresh

	local word, rest = string.match(body, "^(%S+)%s*(.*)$")
	if not word then return end

	local say = AdminNeo.SayCommands and AdminNeo.SayCommands[string.lower(word)]

	if say then
		local args = {}

		for token in string.gmatch(rest, "%S+") do
			args[#args + 1] = token
		end

		local ok, err = pcall(say, ply, args, rest)

		if not ok then
			MsgN("[AdminNeo] Ошибка say-команды " .. word .. ": " .. tostring(err))
		end

		return
	end

	AdminNeo.RunCommand(ply, word, rest, "chat")
end

function AdminNeo.ParseSingleTarget(actor, argsString)
	local targets, rest, err = AdminNeo.ParseTargets(actor, argsString)
	if not targets then return nil, nil, err end

	if #targets > 1 then
		local names = {}

		for i = 1, math.min(#targets, 6) do
			names[#names + 1] = targets[i]:Nick()
		end

		return nil, nil, "подходит несколько игроков: " .. table.concat(names, ", ")
	end

	return targets[1], rest
end
util.AddNetworkString("AdminNeo_CmdSuggest")

net.Receive("AdminNeo_CmdSuggest", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "cmdsuggest", 2) then return end

	local out = {}

	for name, def in pairs(AdminNeo.Commands) do
		if not def.hidden and AdminNeo.HasPermission(ply, def.permission, def.minLevel) then
			out[name] = { usage = def.usage or "", desc = def.desc or "" }
		end
	end

	for alias, name in pairs(AdminNeo.CommandAliases) do
		if alias ~= name and out[name] then
			out[alias] = out[name]
		end
	end

	net.Start("AdminNeo_CmdSuggest")
		net.WriteString(util.TableToJSON(out))
	net.Send(ply)
end)
function AdminNeo.ParseDuration(text, defaultSeconds)
	text = string.Trim(tostring(text or ""))

	local total = 0
	local rest = text

	for _ = 1, 6 do
		local num, unit, tail = string.match(rest, "^(%d+%.?%d*)%s*([smhdwySMHDWY]?)%s*(.*)$")

		if not num then break end

		local value = tonumber(num) or 0
		unit = string.lower(unit or "")

		if unit == "" then
			total = total + value * 60
		elseif unit == "s" then
			total = total + value
		elseif unit == "m" then
			total = total + value * 60
		elseif unit == "h" then
			total = total + value * 3600
		elseif unit == "d" then
			total = total + value * 86400
		elseif unit == "w" then
			total = total + value * 604800
		elseif unit == "y" then
			total = total + value * 31536000
		end

		rest = tail

		if rest == "" or not string.match(rest, "^%d") then break end
	end

	if total <= 0 then
		return defaultSeconds or 0, text
	end

	return total, rest
end

-- --------------------------------------------------------------------
--  sv_database.lua — хранение игроков и банов
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.PlayerGroups = AdminNeo.PlayerGroups or {}
AdminNeo.Bans = AdminNeo.Bans or {}
AdminNeo.NextBanID = 1

AdminNeo.Storage = {
	players = "adminneo/players.txt",
	bans = "adminneo/bans.txt",
	logs = "adminneo/logs.txt",
	groups = "adminneo/groups.txt",
	teams = "adminneo/teams.txt",
	access = "adminneo/access.txt",
	jail = "adminneo/jail.txt",
	jailzone = "adminneo/jailzone.json",
	jailstate = "adminneo/jailstate.json",
	motd = "adminneo/motd.txt",
	motdConfig = "adminneo/motd.json",
	userprefs = "adminneo/userprefs.txt",
	loadouts = "adminneo/loadouts.json",
	loadoutcfg = "adminneo/loadout.json",
	adminbase = "adminneo/adminbase.json",
}

local FILES = AdminNeo.Storage

local function backupPath(path)
	return path .. ".bak"
end

local function writeSafe(path, content)
	if file.Exists(path, "DATA") then
		local old = file.Read(path, "DATA")
		if old and old ~= "" then
			file.Write(backupPath(path), old)
		end
	end

	file.Write(path, content)
end

local function readSafe(path)
	local raw = file.Read(path, "DATA")
	if raw and string.Trim(raw) ~= "" then
		return raw, path
	end

	local backup = file.Read(backupPath(path), "DATA")
	if backup and string.Trim(backup) ~= "" then
		MsgN("[AdminNeo] Файл " .. path .. " пуст, читаю резервную копию .bak")
		return backup, backupPath(path)
	end

	return nil
end

function AdminNeo.DecodeJsonFile(path)
	local raw, source = readSafe(path)
	if not raw then return nil end

	local ok, data = pcall(util.JSONToTable, raw)
	if ok and istable(data) then return data end

	MsgN("[AdminNeo] Файл " .. path .. " повреждён, сохраняю копию и пробую .bak")
	file.Write(path .. ".broken." .. os.time(), raw)

	if source ~= backupPath(path) then
		local backup = file.Read(backupPath(path), "DATA")
		if backup then
			local ok2, data2 = pcall(util.JSONToTable, backup)
			if ok2 and istable(data2) then return data2 end
		end
	end

	return nil
end

function AdminNeo.SaveJsonFile(path, data)
	writeSafe(path, util.TableToJSON(data, true))
end

function AdminNeo.LoadPlayerGroups()
	AdminNeo.PlayerGroups = {}

	local data = AdminNeo.DecodeJsonFile(FILES.players)
	if not istable(data) then return 0 end

	for steamid, record in pairs(data) do
		if istable(record) and record.group then
			AdminNeo.PlayerGroups[tostring(steamid)] = {
				group = tostring(record.group),
				expires = tonumber(record.expires) or 0,
				name = tostring(record.name or ""),
			}
		end
	end

	return table.Count(AdminNeo.PlayerGroups)
end

function AdminNeo.SavePlayersFile()
	AdminNeo.SaveJsonFile(FILES.players, AdminNeo.PlayerGroups)
end

function AdminNeo.SavePlayerGroup(steamid, group, expires, name)
	AdminNeo.PlayerGroups[steamid] = {
		group = group,
		expires = math.floor(expires or 0),
		name = name or "",
	}

	AdminNeo.SavePlayersFile()
end

function AdminNeo.ClearPlayerGroup(steamid)
	AdminNeo.PlayerGroups[steamid] = nil
	AdminNeo.SavePlayersFile()
end

function AdminNeo.LoadBans()
	AdminNeo.Bans = {}

	local data = AdminNeo.DecodeJsonFile(FILES.bans)
	local maxID = 0

	if istable(data) then
		for _, record in ipairs(data) do
			if istable(record) and record.steamid then
				record.id = tonumber(record.id) or 0
				record.expires = tonumber(record.expires) or 0
				record.created = tonumber(record.created) or 0
				record.lifted_at = tonumber(record.lifted_at) or 0
				record.lifted_by = tostring(record.lifted_by or "")
				record.reason = tostring(record.reason or "")
				record.name = tostring(record.name or "")
				record.admin_name = tostring(record.admin_name or "")

				AdminNeo.Bans[#AdminNeo.Bans + 1] = record

				if record.id > maxID then
					maxID = record.id
				end
			end
		end
	end

	AdminNeo.NextBanID = maxID + 1
	return #AdminNeo.Bans
end

function AdminNeo.SaveBansFile()
	AdminNeo.SaveJsonFile(FILES.bans, AdminNeo.Bans)
end

function AdminNeo.GetActiveBan(steamid64)
	for i = #AdminNeo.Bans, 1, -1 do
		local ban = AdminNeo.Bans[i]

		if ban.steamid == steamid64 and ban.lifted_at == 0 then
			if ban.expires > 0 and ban.expires <= os.time() then
				return nil, ban
			end

			return ban
		end
	end

	return nil
end

function AdminNeo.AddBan(actor, steamid64, name, minutes, reason)
	local expires = 0

	if minutes and minutes > 0 then
		expires = os.time() + math.floor(minutes * 60)
	end

	local record = {
		id = AdminNeo.NextBanID,
		steamid = steamid64,
		name = name or "",
		admin_name = IsValid(actor) and actor:Nick() or "КОНСОЛЬ",
		admin_steamid = IsValid(actor) and actor:SteamID64() or "CONSOLE",
		reason = reason or "",
		created = os.time(),
		expires = expires,
		lifted_by = "",
		lifted_at = 0,
	}

	AdminNeo.NextBanID = AdminNeo.NextBanID + 1
	AdminNeo.Bans[#AdminNeo.Bans + 1] = record
	AdminNeo.SaveBansFile()

	return record
end

function AdminNeo.LiftBan(record, actor, reason)
	if not istable(record) then return false end

	record.lifted_at = os.time()
	record.lifted_by = IsValid(actor) and actor:Nick() or "КОНСОЛЬ"
	record.lift_reason = AdminNeo.CleanText(reason or "", 140)

	AdminNeo.SaveBansFile()
	return true
end

function AdminNeo.GetOnlineBans()
	local list = {}

	for _, ban in ipairs(AdminNeo.Bans) do
		local expired = ban.expires > 0 and ban.expires <= os.time()

		if ban.lifted_at == 0 and not expired then
			list[#list + 1] = ban
		end
	end

	return list
end

function AdminNeo.InitDatabase()
	file.CreateDir("adminneo")
	AdminNeo.LoadPlayerGroups()
	AdminNeo.LoadBans()
end

-- --------------------------------------------------------------------
--  sv_groups.lua — группы, уровни и права
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.Groups = AdminNeo.Groups or {}

local C = AdminNeo.Config

local function readGroupsFile()
	local raw = file.Read(C.GroupsFile, "DATA")
	if not raw or raw == "" then return nil end

	local ok, data = pcall(util.JSONToTable, raw)
	if not ok or not istable(data) then
		MsgN("[AdminNeo] Не удалось прочитать " .. C.GroupsFile .. " (ожидается JSON).")
		return nil
	end

	return data
end

function AdminNeo.BuildGroups()
	local source = table.Copy(AdminNeo.GroupDefaults)
	local overrides = readGroupsFile()

	if not overrides then
		file.Write(C.GroupsFile, util.TableToJSON(AdminNeo.GroupDefaults, true))
	else
		for name, group in pairs(overrides) do
			if istable(group) then
				source[name] = group
			end
		end
	end

	AdminNeo.Groups = {}

	for name, group in pairs(source) do
		if istable(group) and not group.removed then
			local color = group.color
			if istable(color) then
				group.color = Color(tonumber(color[1]) or 200, tonumber(color[2]) or 200, tonumber(color[3]) or 200)
			elseif not IsColor(color) then
				group.color = Color(200, 200, 200)
			end

			group.name = name
			group.title = group.title or name
			group.level = tonumber(group.level) or 0
			group.perms = group.perms or {}
			group.denies = group.denies or {}

			if C.ApplyDefaultPermissions then
				AdminNeo.MergeDefaultPermissions(group)
			end

			AdminNeo.Groups[name] = group
		end
	end

	AdminNeo.ResolveGroupPermissions()
end

function AdminNeo.MergeDefaultPermissions(group)
	local defaults = AdminNeo.GroupDefaults and AdminNeo.GroupDefaults[group.name]
	if not defaults or not istable(defaults.perms) then return false end

	local known = {}

	for _, perm in ipairs(group.perms) do
		known[perm] = true
	end

	for _, perm in ipairs(group.denies) do
		known[perm] = true
	end

	local changed = false

	for _, perm in ipairs(defaults.perms) do
		if not known[perm] then
			group.perms[#group.perms + 1] = perm
			known[perm] = true
			changed = true
		end
	end

	return changed
end

function AdminNeo.ResolveGroupPermissions()
	for _, group in pairs(AdminNeo.Groups) do
		local resolved = {}
		local denies = {}
		local current = group
		local guard = 0
		local seen = { [group.name] = true }

		while current and guard < 32 do
			for _, perm in ipairs(current.perms or {}) do
				resolved[perm] = true
			end

			for _, perm in ipairs(current.denies or {}) do
				denies[perm] = true
			end

			if current.inherits then
				local parent = AdminNeo.Groups[current.inherits]
				if not parent or seen[parent.name] then break end
				seen[parent.name] = true
				current = parent
			else
				current = nil
			end

			guard = guard + 1
		end

		group.resolved = resolved
		group.resolvedDenies = denies
	end
end

function AdminNeo.SortedGroups()
	local list = {}

	for _, group in pairs(AdminNeo.Groups) do
		list[#list + 1] = group
	end

	table.sort(list, function(a, b)
		if a.level == b.level then return a.name < b.name end
		return a.level < b.level
	end)

	return list
end

function AdminNeo.GroupNames()
	local names = {}

	for _, group in ipairs(AdminNeo.SortedGroups()) do
		names[#names + 1] = group.name
	end

	return names
end

function AdminNeo.GetGroupName(ply)
	if not IsValid(ply) then return C.DefaultGroup end

	local steamid = ply:SteamID64()
	local record = AdminNeo.PlayerGroups[steamid]

	if AdminNeo.IsOwner(ply) and AdminNeo.Groups[C.OwnerGroupName] then
		return C.OwnerGroupName
	end

	if record then
		if record.expires > 0 and record.expires <= os.time() then
			return C.DefaultGroup
		elseif record.group and AdminNeo.Groups[record.group] then
			return record.group
		end
	end

	if C.UseGModUsergroup and isfunction(ply.GetUserGroup) then
		local usergroup = ply:GetUserGroup()
		if usergroup and usergroup ~= "" and AdminNeo.Groups[usergroup] then
			return usergroup
		end
	end

	return C.DefaultGroup
end

function AdminNeo.GetGroup(ply)
	local name = AdminNeo.GetGroupName(ply)
	return AdminNeo.Groups[name] or AdminNeo.Groups[C.DefaultGroup]
end

function AdminNeo.GetLevel(ply)
	local group = AdminNeo.GetGroup(ply)
	local level = group and group.level or 0

	if AdminNeo.IsOwner(ply) then
		return math.max(level, tonumber(C.OwnerLevel) or 100)
	end

	return level
end

function AdminNeo.IsPermissionDenied(ply, permission)
	if not IsValid(ply) or not permission then return false end
	if AdminNeo.IsOwner(ply) then return false end

	local access = AdminNeo.UserAccess and AdminNeo.UserAccess[ply:SteamID64()]
	if access and access.deny and (access.deny[permission] or access.deny["*"]) then
		return true
	end

	local group = AdminNeo.GetGroup(ply)
	if group and group.resolvedDenies and (group.resolvedDenies[permission] or group.resolvedDenies["*"]) then
		return true
	end

	return false
end

function AdminNeo.HasPermission(ply, permission)
	if not IsValid(ply) then return true end
	if not permission then return true end
	if AdminNeo.IsOwner(ply) then return true end

	local access = AdminNeo.UserAccess and AdminNeo.UserAccess[ply:SteamID64()]
	if access and access.deny and (access.deny[permission] or access.deny["*"]) then
		return false
	end

	if access and access.allow and (access.allow[permission] or access.allow["*"]) then
		return true
	end

	local group = AdminNeo.GetGroup(ply)
	if not group or not group.resolved then return false end

	if group.resolvedDenies and (group.resolvedDenies[permission] or group.resolvedDenies["*"]) then
		return false
	end

	if group.resolved["*"] then return true end

	return group.resolved[permission] == true
end

function AdminNeo.CanUse(ply, permission, minLevel)
	if not IsValid(ply) then return true end
	if AdminNeo.IsPermissionDenied(ply, permission) then return false end
	if AdminNeo.HasPermission(ply, permission) then return true end
	if minLevel and AdminNeo.GetLevel(ply) >= minLevel then return true end

	return false
end

function AdminNeo.IsStaff(ply)
	return AdminNeo.GetLevel(ply) > 0
end

function AdminNeo.CanTarget(actor, target)
	if not IsValid(target) then return false, "цель недоступна" end
	if not IsValid(actor) then return true end
	if actor == target then return true end
	if AdminNeo.IsOwner(actor) then return true end

	local actorLevel = AdminNeo.GetLevel(actor)
	local targetLevel = AdminNeo.GetLevel(target)

	if actorLevel > targetLevel then return true end

	return false, "у цели такой же или более высокий уровень"
end

function AdminNeo.CountPermissions(group)
	local count = 0

	if group and group.resolved then
		for _ in pairs(group.resolved) do
			count = count + 1
		end
	end

	return count
end

function AdminNeo.PermissionList(group)
	if not group or not group.resolved then return "" end

	local list = {}

	for perm in pairs(group.resolved) do
		list[#list + 1] = perm
	end

	table.sort(list)

	return table.concat(list, ", ")
end

function AdminNeo.DeniedPermissionList(group)
	if not group or not group.resolvedDenies then return "" end

	local list = {}

	for perm in pairs(group.resolvedDenies) do
		list[#list + 1] = perm
	end

	table.sort(list)

	return table.concat(list, ", ")
end

function AdminNeo.CountDeniedPermissions(group)
	local count = 0

	if group and group.resolvedDenies then
		for _ in pairs(group.resolvedDenies) do
			count = count + 1
		end
	end

	return count
end

function AdminNeo.AllPermissions()
	local set = {}

	for _, command in pairs(AdminNeo.Commands) do
		if command.permission then
			set[command.permission] = true
		end
	end

	for _, group in pairs(AdminNeo.Groups) do
		for perm in pairs(group.resolved or {}) do
			if perm ~= "*" then
				set[perm] = true
			end
		end
	end

	for _, entry in ipairs(AdminNeo.PermissionCatalog and AdminNeo.PermissionCatalog() or {}) do
		if entry.name ~= "*" then
			set[entry.name] = true
		end
	end

	local list = {}
	for perm in pairs(set) do
		list[#list + 1] = perm
	end

	table.sort(list)

	return list
end

function AdminNeo.SaveGroupDefinition(name, definition)
	definition = definition or {}

	local existing = AdminNeo.Groups[name]
	if not existing and not definition.create then
		return false, "нет такой группы"
	end

	local overrides = AdminNeo.DecodeJsonFile(AdminNeo.Storage.groups)
	if not istable(overrides) then
		overrides = {}
	end

	local entry = overrides[name] or {}
	local color = definition.color or (existing and existing.color) or Color(200, 200, 200)

	entry.removed = nil
	entry.title = AdminNeo.CleanText(definition.title or (existing and existing.title) or name, 32)
	entry.level = math.floor(tonumber(definition.level) or (existing and existing.level) or 0)
	entry.perms = istable(definition.perms) and definition.perms or (existing and existing.perms) or {}

	if definition.denies ~= nil then
		entry.denies = istable(definition.denies) and definition.denies or nil
	else
		entry.denies = existing and existing.denies or nil
	end

	if definition.inherits ~= nil then
		entry.inherits = definition.inherits ~= "" and definition.inherits or nil
	else
		entry.inherits = existing and existing.inherits or nil
	end

	if IsColor(color) then
		entry.color = { color.r, color.g, color.b }
	elseif istable(color) then
		entry.color = color
	end

	if entry.title == "" then
		entry.title = name
	end

	overrides[name] = entry
	AdminNeo.SaveJsonFile(AdminNeo.Storage.groups, overrides)
	AdminNeo.BuildGroups()

	return true
end

function AdminNeo.DeleteGroupDefinition(name)
	local overrides = AdminNeo.DecodeJsonFile(AdminNeo.Storage.groups)
	if not istable(overrides) then
		overrides = {}
	end

	overrides[name] = { removed = true }
	AdminNeo.SaveJsonFile(AdminNeo.Storage.groups, overrides)
	AdminNeo.BuildGroups()

	return true
end

function AdminNeo.ReassignGroup(from, to)
	local changed = false

	for _, record in pairs(AdminNeo.PlayerGroups) do
		if record.group == from then
			record.group = to
			record.expires = 0
			changed = true
		end
	end

	if changed then
		AdminNeo.SavePlayersFile()
	end

	return changed
end

-- --------------------------------------------------------------------
--  sv_logs.lua — журнал действий
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
local C = AdminNeo.Config

local LOG_FILE = "adminneo/logs.txt"
local MAX_MEMORY = 200
local MAX_FILE_SIZE = 8 * 1024 * 1024

AdminNeo.RecentLogs = AdminNeo.RecentLogs or {}
AdminNeo.LogWrites = AdminNeo.LogWrites or 0

local function field(value, max)
	value = AdminNeo.CleanText(value or "", max or 200)
	local cleaned = string.gsub(value, "|", "/")
	return cleaned
end

local function buildLine(entry)
	return table.concat({
		tostring(entry.time),
		AdminNeo.FormatShortTime(entry.time),
		field(entry.action, 40),
		field(entry.actor, 64),
		field(entry.target or "", 64),
		field(entry.details or "", 200),
		field(entry.kind or "admin", 12),
	}, "|")
end

local function pushRecent(entry)
	table.insert(AdminNeo.RecentLogs, 1, entry)

	while #AdminNeo.RecentLogs > MAX_MEMORY do
		table.remove(AdminNeo.RecentLogs, #AdminNeo.RecentLogs)
	end
end

local function readLines()
	local raw = file.Read(LOG_FILE, "DATA")
	if not raw or string.Trim(raw) == "" then return {} end

	local lines = {}
	for line in string.gmatch(raw, "[^\r\n]+") do
		line = string.Trim(line)
		if line ~= "" then
			lines[#lines + 1] = line
		end
	end

	return lines
end

function AdminNeo.Log(action, actor, target, details, quiet, kind)
	local entry = {
		time = os.time(),
		action = action,
		actor = IsValid(actor) and actor:Nick() or "КОНСОЛЬ",
		target = IsValid(target) and target:Nick() or "",
		details = details or "",
		kind = kind or "admin",
	}

	file.Append(LOG_FILE, buildLine(entry) .. "\n")
	pushRecent(entry)

	AdminNeo.LogWrites = AdminNeo.LogWrites + 1
	if AdminNeo.LogWrites % 200 == 0 then
		local size = file.Size(LOG_FILE, "DATA") or 0
		if size > MAX_FILE_SIZE then
			AdminNeo.PruneLogs()
		end
	end

	if C.LogToConsole then
		MsgN(string.format("[AdminNeo] %s | %s -> %s | %s",
			entry.action,
			entry.actor,
			entry.target ~= "" and entry.target or "-",
			entry.details ~= "" and entry.details or "-"
		))
	end

	if quiet then return end

	local text = string.format("%s: %s", entry.actor, entry.action)
	if entry.target ~= "" then
		text = text .. " (" .. entry.target .. ")"
	end
	if entry.details ~= "" then
		text = text .. " — " .. entry.details
	end

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and ply ~= actor and AdminNeo.HasPermission(ply, "logs") then
			AdminNeo.NetNotify(ply, text, C.AccentColor)
		end
	end
end

function AdminNeo.LogPlayerEvent(action, actor, target, details)
	AdminNeo.Log(action, actor, target, details, true, "player")
end

function AdminNeo.LogConnect(ply)
	if not C.LogConnections or not IsValid(ply) then return end

	local group = AdminNeo.GetGroup(ply)
	local ip = "?"

	pcall(function()
		ip = string.match(tostring(ply:IPAddress()), "^([^:]+)") or "?"
	end)

	AdminNeo.Log("подключение", ply, nil, string.format("группа: %s, ip: %s", group and group.title or "?", ip), true, "player")
end

function AdminNeo.FetchLogs(limit)
	limit = math.Clamp(tonumber(limit) or 15, 1, 40)

	local raw = file.Read(LOG_FILE, "DATA")
	if not raw or string.Trim(raw) == "" then return nil end

	local result = {}
	local total = 0

	for line in string.gmatch(raw, "[^\r\n]+") do
		total = total + 1
	end

	local skip = math.max(total - limit, 0)
	local index = 0

	for line in string.gmatch(raw, "[^\r\n]+") do
		index = index + 1
		if index > skip then
			local parts = string.Explode("|", line)
			local text = string.format("%s | %s | %s", parts[2] or "?", parts[4] or "?", parts[3] or "?")

			if parts[5] and parts[5] ~= "" then
				text = text .. " -> " .. parts[5]
			end
			if parts[6] and parts[6] ~= "" then
				text = text .. " | " .. parts[6]
			end

			result[#result + 1] = text
		end
	end

	if #result == 0 then return nil end

	return table.concat(result, "\n")
end

function AdminNeo.FetchLogRecords(limit)
	limit = math.Clamp(tonumber(limit) or 40, 1, 100)

	local lines = readLines()
	if #lines == 0 then return {} end

	local records = {}
	local first = math.max(#lines - limit + 1, 1)

	for i = #lines, first, -1 do
		local parts = string.Explode("|", lines[i])

		records[#records + 1] = {
			time = tonumber(parts[1]) or 0,
			action = parts[3] or "",
			actor = parts[4] or "",
			target = parts[5] or "",
			details = parts[6] or "",
			kind = parts[7] or "admin",
		}
	end

	return records
end

function AdminNeo.PruneLogs()
	local lines = readLines()
	if #lines == 0 then return 0 end

	local cutoff = os.time() - (C.LogRetentionDays * 86400)
	local kept = {}

	for _, line in ipairs(lines) do
		local stamp = tonumber(string.match(line, "^(%d+)|")) or 0
		if stamp >= cutoff then
			kept[#kept + 1] = line
		end
	end

	if #kept > C.LogMaxRows then
		local trimmed = {}
		local first = #kept - C.LogMaxRows + 1

		for i = first, #kept do
			trimmed[#trimmed + 1] = kept[i]
		end

		kept = trimmed
	end

	file.Write(LOG_FILE, #kept > 0 and (table.concat(kept, "\n") .. "\n") or "")
	return #kept
end

function AdminNeo.ClearLogs()
	file.Write(LOG_FILE, "")
	AdminNeo.RecentLogs = {}
	return true
end

timer.Create("AdminNeo_PruneLogs", 3600, 0, AdminNeo.PruneLogs)

-- --------------------------------------------------------------------
--  sv_playerlogs.lua — журнал событий игроков (смерти, подключения)
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local function deathWeapon(inflictor)
	if IsValid(inflictor) and isfunction(inflictor.GetClass) then
		return inflictor:GetClass()
	end

	return ""
end

hook.Add("PlayerDeath", "AdminNeo_PlayerDeathLog", function(victim, inflictor, attacker)
	if not IsValid(victim) then return end

	if attacker == victim then
		AdminNeo.LogPlayerEvent("самоубийство", victim, victim, deathWeapon(inflictor))
	elseif IsValid(attacker) and attacker:IsPlayer() then
		AdminNeo.LogPlayerEvent("убийство", attacker, victim, deathWeapon(inflictor))
	else
		AdminNeo.LogPlayerEvent("смерть", nil, victim, deathWeapon(inflictor))
	end
end)

hook.Add("PlayerDisconnected", "AdminNeo_PlayerLeaveLog", function(ply)
	if not IsValid(ply) then return end

	AdminNeo.LogPlayerEvent("выход", ply, nil, "")
end)

-- --------------------------------------------------------------------
--  sv_compat.lua — синхронизация с usergroup Garry's Mod
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
local C = AdminNeo.Config

function AdminNeo.SyncUsergroup(ply, force, override)
	if not C.SyncGModUsergroup or not IsValid(ply) then return false end
	if AdminNeo.IsOwner(ply) then return false end

	if ply.AdminNeo_OriginalUsergroup == nil and isfunction(ply.GetUserGroup) then
		ply.AdminNeo_OriginalUsergroup = ply:GetUserGroup() or ""
	end

	local record = AdminNeo.PlayerGroups[ply:SteamID64()]
	local groupName = override or AdminNeo.GetGroupName(ply)
	if not groupName or groupName == "" then return false end

	if not force and not record and groupName == C.DefaultGroup then
		return true
	end

	if isfunction(ply.GetUserGroup) and ply:GetUserGroup() == groupName then
		return true
	end

	return pcall(function()
		ply:SetUserGroup(groupName)
	end)
end

function AdminNeo.RestoreUsergroup(ply)
	if not IsValid(ply) then return false end

	local original = ply.AdminNeo_OriginalUsergroup
	if not original or original == "" then
		original = C.DefaultGroup
	end

	return AdminNeo.SyncUsergroup(ply, true, original)
end

function AdminNeo.GetPublicGroup(ply)
	local group = AdminNeo.GetGroup(ply)

	if not group then
		return { name = C.DefaultGroup, title = C.DefaultGroup, level = 0, color = Color(200, 200, 200) }
	end

	return {
		name = group.name,
		title = group.title,
		level = group.level,
		color = group.color,
	}
end

local function connectEasyChat()
	if not C.EasyChatCompat then return end
	if not EasyChat or not istable(EasyChat) then return end

	local receive = EasyChat.ReceiveGlobalMessage
	if isfunction(receive) and receive ~= AdminNeo.EasyChatReceive then
		local function hooked(ply, message, isTeam, isLocal)
			if IsValid(ply) and type(message) == "string" and AdminNeo.TryProcessChat(ply, message, "easychat") then
				return
			end

			return receive(ply, message, isTeam, isLocal)
		end

		AdminNeo.EasyChatReceive = hooked
		EasyChat.ReceiveGlobalMessage = hooked
		EasyChat.AdminNeoHooked = true
	end

	local send = EasyChat.SendGlobalMessage
	if isfunction(send) and send ~= AdminNeo.EasyChatSend then
		local function hookedSend(ply, message, isTeam, isLocal, skipPlayerSay)
			if IsValid(ply) and type(message) == "string" and AdminNeo.TryProcessChat(ply, message, "easychat") then
				return
			end

			return send(ply, message, isTeam, isLocal, skipPlayerSay)
		end

		AdminNeo.EasyChatSend = hookedSend
		EasyChat.SendGlobalMessage = hookedSend
	end

	if AdminNeo.EasyChatReceive then
		MsgN("[AdminNeo] EasyChat найден: команды ! и / перехватываются до отправки в чат.")
	end
end

hook.Add("PlayerSayTransform", "AdminNeo_EasyChatFallback", function(ply, message)
	if not C.EasyChatCompat or not IsValid(ply) then return end

	local text = message
	if istable(message) then
		text = message[1] or message.msg
	end
	if type(text) ~= "string" then return end

	pcall(AdminNeo.TryProcessChat, ply, text, "easychat")
end)

hook.Add("InitPostEntity", "AdminNeo_EasyChatInit", connectEasyChat)
timer.Simple(3, connectEasyChat)
timer.Simple(10, connectEasyChat)
timer.Create("AdminNeo_EasyChatWatch", 30, 0, connectEasyChat)

timer.Create("AdminNeo_GroupExpiry", 30, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		local record = AdminNeo.PlayerGroups[ply:SteamID64()]

		if record and record.expires > 0 and record.expires <= os.time() then
			AdminNeo.ClearPlayerGroup(ply:SteamID64())
			AdminNeo.RestoreUsergroup(ply)
			if AdminNeo.ApplyTeam then AdminNeo.ApplyTeam(ply, true) end
			AdminNeo.Notify(ply, "Срок вашей группы истёк.", C.ErrorColor)
			AdminNeo.Log("истечение группы", nil, ply, record.group)
		end
	end
end)

-- --------------------------------------------------------------------
--  sv_perms.lua — каталог прав для меню
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local CATEGORY_ORDER = {
	"Наказания",
	"Игроки",
	"Чат",
	"Права и группы",
	"Сервер",
	"Прочее",
}

local CATEGORY_BY_PERM = {
	kick = "Наказания", gag = "Наказания", mute = "Наказания", slay = "Наказания",
	slayall = "Наказания", freeze = "Наказания", slap = "Наказания", ban = "Наказания",
	banid = "Наказания", unban = "Наказания", bans = "Наказания", jail = "Наказания",
	unjail = "Наказания", banpos = "Наказания", darkrp = "DarkRP", jailpos = "Наказания", jailtp = "Наказания", jailzone = "Наказания", blind = "Наказания",
	unblind = "Наказания", cloak = "Наказания", uncloak = "Наказания", votekick = "Наказания",
	voteban = "Наказания", votemap = "Наказания",

	god = "Игроки", noclip = "Игроки", hp = "Игроки", armor = "Игроки", strip = "Игроки",
	respawn = "Игроки", give = "Игроки", speed = "Игроки", ignite = "Игроки",
	extinguish = "Игроки", tp = "Игроки", bring = "Игроки", ["return"] = "Игроки", send = "Игроки",
	adminmode = "Игроки",

	asay = "Чат", psay = "Чат", tsay = "Чат", csay = "Чат", motd = "Чат", sound = "Чат",

	setgroup = "Права и группы", removeuser = "Права и группы", userallow = "Права и группы",
	userdeny = "Права и группы", useraccess = "Права и группы", groupallow = "Права и группы",
	groupdeny = "Права и группы", groups = "Права и группы", teams = "Права и группы",

	map = "Сервер", cexec = "Сервер", rcon = "Сервер", reload = "Сервер", cleanup = "Сервер",
	settings = "Сервер", cvar = "Сервер", cvars = "Сервер",
	clean = "Сервер", clearlogs = "Сервер", logs = "Сервер", loadout = "Сервер",
	abase = "Игроки", abaseset = "Сервер",
}

local function categoryRank(name)
	for index, value in ipairs(CATEGORY_ORDER) do
		if value == name then return index end
	end

	return #CATEGORY_ORDER + 1
end

function AdminNeo.PermissionCatalog()
	local list = {}
	local seen = {}

	local function add(name, desc, category)
		name = string.lower(tostring(name or ""))
		if name == "" or name == "*" or seen[name] then return end

		seen[name] = true

		list[#list + 1] = {
			name = name,
			desc = tostring(desc or ""),
			category = tostring(category or CATEGORY_BY_PERM[name] or "Прочее"),
		}
	end

	for _, command in pairs(AdminNeo.Commands or {}) do
		if command.permission then
			add(command.permission, command.desc, command.category or CATEGORY_BY_PERM[command.permission])
		end
	end

	for access, entry in pairs(AdminNeo.AccessRegistry or {}) do
		if istable(entry) then
			add(access, entry.desc, entry.category ~= "" and entry.category or nil)
		end
	end

	if istable(ulx) and istable(ulx.commands) then
		for _, command in pairs(ulx.commands) do
			if istable(command) and command.access then
				add(command.access, command.help or command.cmd, command.category or "ULX")
			end
		end
	end

	table.sort(list, function(a, b)
		local rankA = categoryRank(a.category)
		local rankB = categoryRank(b.category)

		if rankA ~= rankB then return rankA < rankB end
		if a.category ~= b.category then return a.category < b.category end

		return a.name < b.name
	end)

	return list
end

-- --------------------------------------------------------------------
--  sv_settings.lua — серверные настройки через конвары
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_SetCvar")

local function normalize(name)
	return string.lower(tostring(name or ""))
end

function AdminNeo.FindServerSetting(name)
	name = normalize(name)

	for _, entry in ipairs(AdminNeo.ServerSettings or {}) do
		if normalize(entry.cvar) == name then
			return entry
		end
	end

	return nil
end

function AdminNeo.ServerSettingValue(entry)
	local convar = GetConVar(entry.cvar)
	if not convar then return nil end

	if entry.type == "bool" then
		return convar:GetBool() and 1 or 0
	end

	return math.Round(convar:GetFloat())
end

function AdminNeo.SettingsForMenu()
	local list = {}

	for _, entry in ipairs(AdminNeo.ServerSettings or {}) do
		local value = AdminNeo.ServerSettingValue(entry)
		if value ~= nil then
			list[#list + 1] = {
				cvar = entry.cvar,
				label = entry.label,
				type = entry.type,
				category = entry.category or "Прочее",
				min = entry.min or 0,
				max = entry.max or 0,
				value = value,
			}
		end
	end

	return list
end

function AdminNeo.SetServerSetting(ply, name, value)
	local entry = AdminNeo.FindServerSetting(name)

	if not entry then
		return false, "неизвестный параметр"
	end

	local convar = GetConVar(entry.cvar)
	if not convar then
		return false, "параметр недоступен на этом сервере"
	end

	if entry.type == "bool" then
		local on = value == true or value == 1 or value == "1" or value == "true" or value == "on"

		RunConsoleCommand(entry.cvar, on and "1" or "0")
		AdminNeo.Log("настройка сервера", ply, nil, string.format("%s = %d", entry.cvar, on and 1 or 0))

		return true
	end

	local number = tonumber(value)
	if not number then
		return false, "нужно числовое значение"
	end

	number = math.Clamp(number, entry.min or 0, entry.max or number)
	RunConsoleCommand(entry.cvar, tostring(math.Round(number)))
	AdminNeo.Log("настройка сервера", ply, nil, string.format("%s = %d", entry.cvar, math.Round(number)))

	return true
end

net.Receive("AdminNeo_SetCvar", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.CanUse(ply, "settings", 90) then
		AdminNeo.Notify(ply, "Недостаточно прав для настроек сервера.", C.ErrorColor)
		return
	end

	local raw = net.ReadString()
	if #raw > 512 then return end

	local payload = util.JSONToTable(raw or "")
	if not istable(payload) then return end

	local ok, reason = AdminNeo.SetServerSetting(ply, payload.cvar or payload.name, payload.value)

	if not ok then
		AdminNeo.Notify(ply, "Не удалось применить: " .. tostring(reason or "ошибка"), C.ErrorColor)
		return
	end

	AdminNeo.Notify(ply, string.format("%s = %s", tostring(payload.cvar or payload.name), tostring(payload.value)), C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

AdminNeo.RegisterCommand({
	name = "cvar",
	permission = "settings",
	minLevel = 90,
	usage = "<параметр> [значение]",
	desc = "Прочитать или изменить параметр сервера",
	fn = function(ply, args)
		local name, rest = string.match(string.Trim(args or ""), "^(%S*)%s*(.*)$")

		if not name or name == "" then
			AdminNeo.Notify(ply, "Укажите параметр, например: !cvar sv_gravity 400", C.ErrorColor)
			return
		end

		local entry = AdminNeo.FindServerSetting(name)

		if not entry then
			AdminNeo.Notify(ply, "Этот параметр не в списке разрешённых.", C.ErrorColor)
			return
		end

		local value = AdminNeo.ServerSettingValue(entry)
		if value == nil then
			AdminNeo.Notify(ply, "Параметр недоступен на сервере.", C.ErrorColor)
			return
		end

		if string.Trim(rest) == "" then
			AdminNeo.Notify(ply, string.format("%s = %s", entry.cvar, tostring(value)), C.AccentColor)
			return
		end

		local ok, reason = AdminNeo.SetServerSetting(ply, entry.cvar, rest)

		if not ok then
			AdminNeo.Notify(ply, tostring(reason), C.ErrorColor)
			return
		end

		AdminNeo.Notify(ply, string.format("%s = %s", entry.cvar, tostring(AdminNeo.ServerSettingValue(entry))), C.SuccessColor)
	end,
})

AdminNeo.RegisterCommand({
	name = "cvars",
	usage = "",
	desc = "Список доступных настроек сервера",
	fn = function(ply)
		local lines = {}

		for _, entry in ipairs(AdminNeo.ServerSettings or {}) do
			local value = AdminNeo.ServerSettingValue(entry)
			if value ~= nil then
				lines[#lines + 1] = string.format("%s [%s] — %s", entry.cvar, tostring(value), entry.label)
			end
		end

		if #lines == 0 then
			AdminNeo.Notify(ply, "Настройки недоступны.", C.ErrorColor)
			return
		end

		AdminNeo.Notify(ply, table.concat(lines, "\n"), C.AccentColor, true)
	end,
})
AdminNeo.SilentConsole = false

do
	local data = AdminNeo.DecodeJsonFile("adminneo/notify.txt")

	if istable(data) then
		AdminNeo.SilentConsole = data.silentConsole == true
	end
end

util.AddNetworkString("AdminNeo_SilentConsole")

net.Receive("AdminNeo_SilentConsole", function(_, ply)
	if not IsValid(ply) then return end
	if not AdminNeo.HasPermission(ply, "settings") then return end

	AdminNeo.SilentConsole = net.ReadBit() == 1
	AdminNeo.SaveJsonFile("adminneo/notify.txt", { silentConsole = AdminNeo.SilentConsole })
end)

-- --------------------------------------------------------------------
--  sv_suggest.lua — подсказки команд для клиента
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

util.AddNetworkString("AdminNeo_CmdSuggest")

local function buildSuggestions(ply)
	local list = {}

	for name, command in pairs(AdminNeo.Commands) do
		if not command.hidden and (not command.permission or AdminNeo.CanUse(ply, command.permission, command.minLevel)) then
			local args = {}

			for token in string.gmatch(command.usage or "", "<([^>]+)>") do
				args[#args + 1] = AdminNeo.CleanText(token, 16)
				if #args >= 3 then break end
			end

			list[name] = args
		end
	end

	return list
end

net.Receive("AdminNeo_CmdSuggest", function(_, ply)
	if not IsValid(ply) then return end

	local encoded = util.TableToJSON(buildSuggestions(ply)) or "{}"

	net.Start("AdminNeo_CmdSuggest")
		net.WriteString(encoded)
	net.Send(ply)
end)
