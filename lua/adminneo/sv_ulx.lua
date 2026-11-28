-- ======================================================================
--  AdminNeo — совместимость ULX/ULib
--  Команды ULX и эмуляция ULib для меню.
--
--  Разделы: sv_ulx_admin, sv_ulx_chat, sv_ulx_fun, sv_ulx_server, sv_ulib_compat
-- ======================================================================

-- --------------------------------------------------------------------
--  sv_ulx_admin.lua — админ-команды ULX
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

local function groupLevelGuard(ply, group)
	if not IsValid(ply) then return true end
	return group.level < AdminNeo.GetLevel(ply)
end

local function sanitizeGroupName(value)
	value = string.lower(tostring(value or ""))
	if #value < 2 or #value > 24 then return nil end
	if not string.match(value, "^[%w_%-]+$") then return nil end
	return value
end

local function resolveUser(ply, argsString)
	local first = string.match(string.Trim(argsString or ""), "^(%S+)")

	if not first then
		return nil, nil, nil, "укажите игрока или SteamID"
	end

	local steamid = AdminNeo.NormalizeSteamID(first)
	if steamid then
		local name = ""

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == steamid then
				name = target:Nick()
				break
			end
		end

		if name == "" then
			local record = AdminNeo.PlayerGroups[steamid]
			name = record and record.name or ""
		end

		return steamid, name, nil, nil
	end

	local target, rest, err = AdminNeo.ParseSingleTarget(ply, argsString)
	if not target then
		return nil, nil, nil, err
	end

	return target:SteamID64(), target:Nick(), target, nil
end

AdminNeo.RegisterCommand({
	name = "addgroup",
	permission = "groups",
	usage = "<код> [наследует]",
	desc = "Создать группу (как ulx addgroup)",
	fn = function(ply, args)
		local first, rest = string.match(string.Trim(args or ""), "^(%S+)%s*(.*)$")
		if not first then
			return fail(ply, "Использование: !addgroup helper [moderator]")
		end

		local name = sanitizeGroupName(first)
		if not name then
			return fail(ply, "Код группы: 2–24 символа, латиница, цифры, _ и -.")
		end
		if AdminNeo.Groups[name] then
			return fail(ply, "Группа " .. name .. " уже существует.")
		end

		local inherits = string.lower(string.Trim(rest or ""))
		if inherits ~= "" and not AdminNeo.Groups[inherits] then
			return fail(ply, "Нет группы для наследования: " .. inherits)
		end

		local level = math.Clamp((IsValid(ply) and AdminNeo.GetLevel(ply) or 100) - 1, 0, 99)
		local color = HSVToColor(math.random(0, 359), 0.45, 0.9)

		local saved, reason = AdminNeo.SaveGroupDefinition(name, {
			create = true,
			title = name,
			level = level,
			color = { color.r, color.g, color.b },
			inherits = inherits,
			perms = {},
			denies = {},
		})

		if not saved then
			return fail(ply, reason or "Не удалось создать группу.")
		end

		AdminNeo.Log("создание группы", ply, nil, string.format("%s | уровень %d", name, level))
		done(ply, string.format("Группа %s создана (уровень %d).", name, level))

		if IsValid(ply) then AdminNeo.SendMenuData(ply) end
	end,
})

AdminNeo.RegisterCommand({
	name = "removegroup",
	permission = "groups",
	usage = "<код>",
	desc = "Удалить группу (как ulx removegroup)",
	fn = function(ply, args)
		local name = string.lower(string.Trim(args or ""))
		local group = AdminNeo.Groups[name]

		if not group then
			return fail(ply, "Нет такой группы: " .. tostring(name))
		end
		if name == C.DefaultGroup then
			return fail(ply, "Базовую группу удалить нельзя.")
		end
		if not groupLevelGuard(ply, group) then
			return fail(ply, "Нельзя удалить группу своего уровня или выше.")
		end
		if group.resolved and group.resolved["*"] then
			return fail(ply, "Группу со всеми правами удалить нельзя.")
		end

		local inheritors = {}

		for otherName, other in pairs(AdminNeo.Groups) do
			if other.inherits == name then
				inheritors[#inheritors + 1] = otherName
			end
		end

		AdminNeo.ReassignGroup(name, C.DefaultGroup)

		if AdminNeo.RemoveGroupFromTeams then
			AdminNeo.RemoveGroupFromTeams(name)
		end

		for _, target in ipairs(player.GetAll()) do
			if isfunction(target.GetUserGroup) and target:GetUserGroup() == name then
				pcall(function() target:SetUserGroup(C.DefaultGroup) end)
			end
		end

		for _, otherName in ipairs(inheritors) do
			AdminNeo.SaveGroupDefinition(otherName, { inherits = "" })
		end

		AdminNeo.DeleteGroupDefinition(name)
		AdminNeo.Log("удаление группы", ply, nil, name)
		done(ply, "Группа " .. name .. " удалена, игроки переведены в " .. C.DefaultGroup .. ".")

		if IsValid(ply) then AdminNeo.SendMenuData(ply) end
	end,
})

AdminNeo.RegisterCommand({
	name = "renamegroup",
	permission = "groups",
	usage = "<старая> <новая>",
	desc = "Переименовать группу (как ulx renamegroup)",
	fn = function(ply, args)
		local oldName, newRaw = string.match(string.Trim(args or ""), "^(%S+)%s+(%S+)")

		if not oldName then
			return fail(ply, "Использование: !renamegroup старая новая")
		end

		oldName = string.lower(oldName)
		local old = AdminNeo.Groups[oldName]

		if not old then
			return fail(ply, "Нет такой группы: " .. oldName)
		end
		if not groupLevelGuard(ply, old) then
			return fail(ply, "Нельзя менять группу своего уровня или выше.")
		end

		local newName = sanitizeGroupName(newRaw)
		if not newName then
			return fail(ply, "Новый код: 2–24 символа, латиница, цифры, _ и -.")
		end
		if AdminNeo.Groups[newName] then
			return fail(ply, "Группа " .. newName .. " уже существует.")
		end

		local inheritors = {}
		for otherName, other in pairs(AdminNeo.Groups) do
			if other.inherits == oldName then
				inheritors[#inheritors + 1] = otherName
			end
		end

		local perms, denies = {}, {}

		for _, perm in ipairs(old.perms or {}) do perms[#perms + 1] = perm end
		for _, perm in ipairs(old.denies or {}) do denies[#denies + 1] = perm end

		local saved = AdminNeo.SaveGroupDefinition(newName, {
			create = true,
			title = old.title,
			level = old.level,
			color = { old.color.r, old.color.g, old.color.b },
			inherits = old.inherits or "",
			perms = perms,
			denies = denies,
		})

		if not saved then
			return fail(ply, "Не удалось создать новую группу.")
		end

		AdminNeo.ReassignGroup(oldName, newName)

		for _, team in ipairs(AdminNeo.Teams or {}) do
			for index, groupName in ipairs(team.groups or {}) do
				if groupName == oldName then
					team.groups[index] = newName
				end
			end
		end

		if AdminNeo.SaveTeams then AdminNeo.SaveTeams() end
		if AdminNeo.RefreshTeams then AdminNeo.RefreshTeams() end

		for _, otherName in ipairs(inheritors) do
			AdminNeo.SaveGroupDefinition(otherName, { inherits = newName })
		end

		AdminNeo.DeleteGroupDefinition(oldName)

		for _, target in ipairs(player.GetAll()) do
			if isfunction(target.GetUserGroup) and target:GetUserGroup() == oldName then
				pcall(function() target:SetUserGroup(newName) end)
			end
		end

		AdminNeo.Log("переименование группы", ply, nil, oldName .. " -> " .. newName)
		done(ply, "Группа " .. oldName .. " переименована в " .. newName .. ".")

		if IsValid(ply) then AdminNeo.SendMenuData(ply) end
	end,
})

AdminNeo.RegisterCommand({
	name = "adduserid",
	permission = "setgroup",
	usage = "<steamid> <группа> [минуты]",
	desc = "Выдать группу по SteamID (как ulx adduserid)",
	fn = function(ply, args)
		local first, rest = string.match(string.Trim(args or ""), "^(%S+)%s*(.*)$")
		if not first then
			return fail(ply, "Использование: !adduserid STEAMID64 группа [минуты]")
		end

		local steamid = AdminNeo.NormalizeSteamID(first)
		if not steamid then
			return fail(ply, "Некорректный SteamID.")
		end

		local groupWord, tail = string.match(string.Trim(rest or ""), "^(%S+)%s*(.*)$")
		if not groupWord then
			return fail(ply, "Укажите группу: " .. table.concat(AdminNeo.GroupNames(), ", "))
		end

		local groupName = string.lower(groupWord)
		local group = AdminNeo.Groups[groupName]

		if not group then
			return fail(ply, "Нет такой группы: " .. groupName)
		end
		if IsValid(ply) and not AdminNeo.IsOwner(ply) and group.level >= AdminNeo.GetLevel(ply) then
			return fail(ply, "Нельзя выдать группу своего уровня или выше.")
		end

		local minutes = math.Clamp(tonumber(tail) or 0, 0, C.MaxBanMinutes)
		local expires = minutes > 0 and (os.time() + minutes * 60) or 0
		local name = ""

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == steamid then
				name = target:Nick()
				break
			end
		end

		AdminNeo.SavePlayerGroup(steamid, groupName, expires, name)

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == steamid then
				if AdminNeo.SyncUsergroup then AdminNeo.SyncUsergroup(target, true) end
				if AdminNeo.ApplyTeam then AdminNeo.ApplyTeam(target, true) end
			end
		end

		AdminNeo.Log("выдача группы по ID", ply, nil, string.format("%s -> %s", steamid, groupName))
		done(ply, string.format("%s: группа %s", name ~= "" and name or steamid, group.title))
	end,
})

AdminNeo.RegisterCommand({
	name = "removeuserid",
	permission = "setgroup",
	usage = "<steamid>",
	desc = "Снять группу по SteamID (как ulx removeuserid)",
	fn = function(ply, args)
		local first = string.match(string.Trim(args or ""), "^(%S+)")
		if not first then
			return fail(ply, "Укажите SteamID.")
		end

		local steamid = AdminNeo.NormalizeSteamID(first)
		if not steamid then
			return fail(ply, "Некорректный SteamID.")
		end

		AdminNeo.ClearPlayerGroup(steamid)

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == steamid then
				if AdminNeo.RestoreUsergroup then AdminNeo.RestoreUsergroup(target) end
				if AdminNeo.ApplyTeam then AdminNeo.ApplyTeam(target, true) end
			end
		end

		AdminNeo.Log("снятие группы по ID", ply, nil, steamid)
		done(ply, "Группа снята: " .. steamid)
	end,
})

AdminNeo.RegisterCommand({
	name = "getgroup",
	usage = "<игрок|steamid>",
	desc = "Показать группу игрока",
	fn = function(ply, args)
		local steamid, name, target, err = resolveUser(ply, args)
		if not steamid then return fail(ply, err or "игрок не найден") end

		local group = target and AdminNeo.GetGroup(target) or nil

		if not group then
			local record = AdminNeo.PlayerGroups[steamid]
			group = record and AdminNeo.Groups[record.group] or nil
		end

		if not group then
			group = AdminNeo.Groups[C.DefaultGroup]
		end

		AdminNeo.Notify(ply, string.format("%s: %s (%s), уровень %d",
			name ~= "" and name or steamid,
			group and group.title or "?",
			group and group.name or "?",
			group and group.level or 0
		), C.AccentColor)
	end,
})

AdminNeo.RegisterCommand({
	name = "getgroups",
	usage = "<игрок|steamid>",
	desc = "Показать цепочку групп игрока",
	fn = function(ply, args)
		local steamid, name, target, err = resolveUser(ply, args)
		if not steamid then return fail(ply, err or "игрок не найден") end

		local groupName = target and AdminNeo.GetGroupName(target) or nil

		if not groupName then
			local record = AdminNeo.PlayerGroups[steamid]
			groupName = record and record.group or C.DefaultGroup
		end

		local lines = {}
		local current = AdminNeo.Groups[groupName]
		local guard = 0

		while current and guard < 16 do
			lines[#lines + 1] = string.format("%s (%s), уровень %d", current.title, current.name, current.level)
			current = current.inherits and AdminNeo.Groups[current.inherits] or nil
			guard = guard + 1
		end

		AdminNeo.Notify(ply, string.format("%s:\n%s", name ~= "" and name or steamid, table.concat(lines, "\n")), C.AccentColor, true)
	end,
})

local function buildHelp(ply)
	local lines = {}

	for _, command in ipairs(AdminNeo.AvailableCommands(ply)) do
		lines[#lines + 1] = string.format("!%s %s — %s", command.name, command.usage or "", command.desc or "")
	end

	table.sort(lines)
	return lines
end

AdminNeo.RegisterCommand({
	name = "help",
	aliases = { "commands", "cmds" },
	usage = "[фильтр]",
	desc = "Список доступных команд",
	fn = function(ply, args)
		local filter = string.lower(string.Trim(args or ""))
		local lines = {}

		for _, line in ipairs(buildHelp(ply)) do
			if filter == "" or string.find(string.lower(line), filter, 1, true) then
				lines[#lines + 1] = line
			end
		end

		if #lines == 0 then
			return done(ply, "Команд не найдено.")
		end

		AdminNeo.Notify(ply, string.format("Команды (%d):\n%s", #lines, table.concat(lines, "\n")), C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "ulx",
	usage = "<команда> [аргументы]",
	desc = "Выполнить команду в стиле ULX",
	fn = function(ply, args)
		local word, rest = string.match(string.Trim(args or ""), "^(%S+)%s*(.*)$")

		if not word then
			AdminNeo.RunCommand(ply, "help", "", "ulx")
			return
		end

		local command = AdminNeo.GetCommand(word)
		if not command then
			return fail(ply, "Нет команды «" .. word .. "». Список: !help")
		end

		AdminNeo.RunCommand(ply, word, rest, "ulx")
	end,
})

concommand.Add("ulx", function(ply, command, args)
	if #args == 0 then
		AdminNeo.RunCommand(ply, "help", "", "console")
		return
	end

	local word = table.remove(args, 1)
	AdminNeo.RunCommand(ply, word, table.concat(args, " "), "console")
end)

-- --------------------------------------------------------------------
--  sv_ulx_chat.lua — чат-команды ULX
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_Motd")
util.AddNetworkString("AdminNeo_Sound")

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

function AdminNeo.SayToStaff(text, color)
	for _, target in ipairs(player.GetAll()) do
		if IsValid(target) and AdminNeo.IsStaff(target) then
			AdminNeo.NetNotify(target, text, color or C.AccentColor)
		end
	end
end

function AdminNeo.SayToAll(text, color)
	for _, target in ipairs(player.GetAll()) do
		if IsValid(target) then
			AdminNeo.NetNotify(target, text, color or C.AccentColor)
		end
	end
end

function AdminNeo.CenterPrintAll(text)
	for _, target in ipairs(player.GetAll()) do
		if IsValid(target) then
			pcall(function() target:PrintMessage(HUD_PRINTCENTER, text) end)
		end
	end
end

function AdminNeo.HandleAdminChat(ply, text)
	if not IsValid(ply) or type(text) ~= "string" then return false end
	if string.sub(text, 1, 1) ~= "@" then return false end

	if AdminNeo.IsGagged and AdminNeo.IsGagged(ply) then
		AdminNeo.Notify(ply, "Вам заблокирован чат (gag).", C.ErrorColor)
		return true
	end

	if string.sub(text, 1, 2) == "@@" then
		local message = string.Trim(string.sub(text, 3))
		if message == "" then return false end

		if not AdminNeo.CanUse(ply, "asay", 50) then
			AdminNeo.Notify(ply, "Нет доступа к админ-чату.", C.ErrorColor)
			return true
		end

		local line = string.format("[ADMIN] %s: %s", ply:Nick(), AdminNeo.CleanText(message, 200))
		AdminNeo.SayToAll(line, C.AccentColor)
		AdminNeo.Log("админ-чат всем", ply, nil, message, true)
		return true
	end

	if string.sub(text, 1, 1) == "@" then
		local message = string.Trim(string.sub(text, 2))
		if message == "" then return false end

		if not AdminNeo.CanUse(ply, "asay", 50) then
			AdminNeo.Notify(ply, "Нет доступа к админ-чату.", C.ErrorColor)
			return true
		end

		local line = string.format("[ADMIN] %s: %s", ply:Nick(), AdminNeo.CleanText(message, 200))
		AdminNeo.SayToStaff(line, C.AccentColor)
		AdminNeo.Log("админ-чат", ply, nil, message, true)
		return true
	end

	return false
end

AdminNeo.RegisterCommand({
	name = "asay",
	permission = "asay",
	minLevel = 50,
	usage = "<текст>",
	desc = "Сообщение в админ-чат",
	fn = function(ply, args)
		local text = AdminNeo.CleanText(args or "", 240)
		if text == "" then return fail(ply, "Напишите текст: !asay ...") end

		local nick = IsValid(ply) and ply:Nick() or "КОНСОЛЬ"
		AdminNeo.SayToStaff(string.format("[ADMIN] %s: %s", nick, text), C.AccentColor)
		AdminNeo.Log("админ-чат", ply, nil, text, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "tsay",
	permission = "tsay",
	minLevel = 70,
	usage = "<текст>",
	desc = "Сообщение в чат всем игрокам",
	fn = function(ply, args)
		local text = AdminNeo.CleanText(args or "", 240)
		if text == "" then return fail(ply, "Напишите текст: !tsay ...") end

		AdminNeo.SayToAll(string.format("[ADMIN] %s", text), C.AccentColor)
		AdminNeo.Log("объявление в чат", ply, nil, text, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "csay",
	permission = "csay",
	minLevel = 70,
	usage = "<текст>",
	desc = "Сообщение в центр экрана всем",
	fn = function(ply, args)
		local text = AdminNeo.CleanText(args or "", 240)
		if text == "" then return fail(ply, "Напишите текст: !csay ...") end

		AdminNeo.CenterPrintAll(text)
		AdminNeo.Log("объявление в центр", ply, nil, text, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "psay",
	permission = "psay",
	minLevel = 50,
	usage = "<игрок> <текст>",
	desc = "Личное сообщение игроку",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end

		local text = AdminNeo.CleanText(rest or "", 240)
		if text == "" then return fail(ply, "Напишите текст: !psay ник текст") end

		local nick = IsValid(ply) and ply:Nick() or "КОНСОЛЬ"
		AdminNeo.Notify(target, string.format("[ADMIN] %s: %s", nick, text), C.AccentColor)
		done(ply, "Отправлено " .. target:Nick())
		AdminNeo.Log("личное сообщение", ply, target, text)
	end,
})


AdminNeo.RegisterCommand({
	name = "sound",
	permission = "sound",
	minLevel = 70,
	usage = "<путь>",
	desc = "Проиграть звук всем игрокам",
	fn = function(ply, args)
		local path = string.Trim(args or "")

		if path == "" then
			return fail(ply, "Укажите путь: !sound ambient/alarms/alarm1.wav")
		end
		if #path > 200 or not string.match(path, "^[%w_%-%./]+$") then
			return fail(ply, "Недопустимый путь к звуку.")
		end

		net.Start("AdminNeo_Sound")
			net.WriteString(path)
		net.Broadcast()

		done(ply, "Звук отправлен: " .. path)
		AdminNeo.Log("звук", ply, nil, path)
	end,
})

-- --------------------------------------------------------------------
--  sv_ulx_fun.lua — джейл и развлечения ULX
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_Blind")

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

function AdminNeo.LoadJail()
	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.jail)
	if not istable(data) then return false end

	local pos = data.pos
	local ang = data.ang

	if istable(pos) then
		AdminNeo.JailPos = Vector(tonumber(pos[1]) or 0, tonumber(pos[2]) or 0, tonumber(pos[3]) or 0)
	end

	if istable(ang) then
		AdminNeo.JailAng = Angle(tonumber(ang[1]) or 0, tonumber(ang[2]) or 0, tonumber(ang[3]) or 0)
	end

	return AdminNeo.JailPos ~= nil
end

function AdminNeo.SaveJail()
	if not AdminNeo.JailPos then return end

	local pos = AdminNeo.JailPos
	local ang = AdminNeo.JailAng or Angle(0, 0, 0)

	AdminNeo.SaveJsonFile(AdminNeo.Storage.jail, {
		pos = { pos.x, pos.y, pos.z },
		ang = { ang.p, ang.y, ang.r },
	})
end

function AdminNeo.UnjailPlayer(ply)
	if not IsValid(ply) then return false end

	ply.AdminNeo_JailReturn = nil

	if AdminNeo.TeleportToSpawn then
		AdminNeo.TeleportToSpawn(ply)
	end

	pcall(function() ply:Freeze(false) end)
	ply.AdminNeo_Jailed = nil
	ply.AdminNeo_JailAdminName = nil
	ply.AdminNeo_JailAdminID = nil
	ply.AdminNeo_JailGroup = nil
	ply.AdminNeo_JailUntil = nil
	ply.AdminNeo_JailReason = nil

	if AdminNeo.SendJailInfo then
		AdminNeo.SendJailInfo(ply)
	end

	if AdminNeo.SaveJailState then
		AdminNeo.SaveJailState()
	end

	timer.Remove("AdminNeo_Jail_" .. ply:SteamID64())
	return true
end

AdminNeo.RegisterCommand({
	name = "jailpos",
	permission = "jail",
	minLevel = 70,
	usage = "",
	desc = "Задать точку тюрьмы на своей позиции",
	fn = function(ply)
		if not IsValid(ply) then return end

		local pos = ply:GetPos()
		local tr = util.TraceLine({
			start = pos + Vector(0, 0, 64),
			endpos = pos - Vector(0, 0, 256),
			mask = MASK_PLAYERSOLID,
			filter = ply,
		})

		if tr.Hit and not tr.HitSky then
			pos.z = tr.HitPos.z + 2
		end
		AdminNeo.JailPos = pos
		AdminNeo.JailAng = ply:EyeAngles()
		AdminNeo.SaveJail()

		if AdminNeo.SetJailZone then
			AdminNeo.SetJailZone(pos - Vector(AdminNeo.JailHalf, AdminNeo.JailHalf, -2), pos + Vector(AdminNeo.JailHalf, AdminNeo.JailHalf, AdminNeo.JailHeight))
		end

		for _, target in ipairs(player.GetAll()) do
			if target.AdminNeo_Jailed then
				pcall(AdminNeo.TeleportToJail, target)

				if AdminNeo.SendJailInfo then
					AdminNeo.SendJailInfo(target)
				end
			end
		end

		AdminNeo.Log("точка тюрьмы", ply, nil, "")
		done(ply, "Точка тюрьмы сохранена.")
	end,
})

AdminNeo.RegisterCommand({
	name = "jailtp",
	permission = "jail",
	minLevel = 50,
	usage = "",
	desc = "Телепорт в тюрьму",
	fn = function(ply)
		if not IsValid(ply) then return end
		if not AdminNeo.JailZone and not AdminNeo.JailPos then
			return fail(ply, "Тюрьма не настроена: зона инструментом «Джейл-зона» или !jailpos")
		end

		ply.AdminNeo_ReturnPos = ply:GetPos()
		pcall(function() AdminNeo.TeleportToJail(ply) end)

		done(ply, "Вы в тюрьме.")
	end,
})

AdminNeo.RegisterCommand({
	name = "jail",
	permission = "jail",
	minLevel = 50,
	usage = "<игрок> [время] [причина]",
	desc = "Посадить игрока в тюрьму (0 минут = бессрочно)",
	fn = function(ply, args)
		if not AdminNeo.JailZone and not AdminNeo.JailPos then
			return fail(ply, "Тюрьма не настроена: задайте зону инструментом «Джейл-зона» или точку через !jailpos")
		end

		local targets, rest, err = AdminNeo.ParseTargets(ply, args)
		if not targets then return fail(ply, err) end

		local seconds, reasonText = AdminNeo.ParseDuration(rest, 0)
		local minutes = math.Clamp((tonumber(seconds) or 0) / 60, 0, C.MaxBanMinutes)
		local reason = AdminNeo.CleanText(reasonText ~= "" and reasonText or "не указана", C.MaxReasonLength)
		local count = 0

		for _, target in ipairs(targets) do
			if target.AdminNeo_Jailed then
				fail(ply, target:Nick() .. " уже в тюрьме")
			elseif target.AdminNeo_Banned then
				fail(ply, target:Nick() .. " уже забанен — джейл недоступен")
			elseif AdminNeo.CanTarget(ply, target) then
				local adminGroup = AdminNeo.GetGroup(ply)

				target.AdminNeo_JailReturn = target:GetPos()
				target.AdminNeo_Jailed = true
				target.AdminNeo_JailAdminName = IsValid(ply) and ply:Nick() or "КОНСОЛЬ"
				target.AdminNeo_JailAdminID = IsValid(ply) and ply:SteamID() or "CONSOLE"
				target.AdminNeo_JailGroup = adminGroup and adminGroup.title or ""
				target.AdminNeo_JailUntil = minutes > 0 and (os.time() + minutes * 60) or 0
				target.AdminNeo_JailReason = reason
				if AdminNeo.HolsterWeapons then
					AdminNeo.HolsterWeapons(target)
				end

				pcall(function()
					AdminNeo.TeleportToJail(target)
							end)

				AdminNeo.SendJailInfo(target)
				AdminNeo.SaveJailState()

				if minutes > 0 then
					timer.Create("AdminNeo_Jail_" .. target:SteamID64(), minutes * 60, 1, function()
						if IsValid(target) then
							AdminNeo.UnjailPlayer(target)
							AdminNeo.Notify(target, "Срок тюрьмы истёк.", C.AccentColor)
						end
					end)
				end

				count = count + 1
			end
		end

		if count == 0 then
			return fail(ply, "некого сажать: нет цели или иммунитет")
		end

		AdminNeo.Log("тюрьма", ply, nil, string.format("игроков: %d | %s", count, minutes > 0 and (minutes .. " мин") or "бессрочно"))
		done(ply, "Посажено в тюрьму: " .. count)
	end,
})

AdminNeo.RegisterCommand({
	name = "unjail",
	permission = "jail",
	minLevel = 50,
	usage = "<игрок>",
	desc = "Выпустить игрока из тюрьмы",
	fn = function(ply, args)
		local targets, _, err = AdminNeo.ParseTargets(ply, args)
		if not targets then return fail(ply, err) end

		local count = 0

		for _, target in ipairs(targets) do
			if AdminNeo.CanTarget(ply, target) then
				AdminNeo.UnjailPlayer(target)
				count = count + 1
			end
		end

		if count == 0 then
			return fail(ply, "некого выпускать")
		end

		AdminNeo.Log("освобождение", ply, nil, "игроков: " .. count)
		done(ply, "Выпущено: " .. count)
	end,
})

AdminNeo.RegisterCommand({
	name = "blind",
	permission = "blind",
	minLevel = 50,
	usage = "<игрок> [секунды]",
	desc = "Ослепить игрока (чёрный экран)",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local seconds = math.Clamp(tonumber(rest) or 10, 1, 120)

		net.Start("AdminNeo_Blind")
			net.WriteFloat(seconds)
		net.Send(target)

		AdminNeo.Log("ослепление", ply, target, seconds .. " сек")
		done(ply, string.format("%s ослеплён на %d сек", target:Nick(), seconds))
	end,
})

AdminNeo.RegisterCommand({
	name = "unblind",
	permission = "blind",
	minLevel = 50,
	usage = "<игрок>",
	desc = "Вернуть зрение игроку",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		net.Start("AdminNeo_Blind")
			net.WriteFloat(0)
		net.Send(target)

		AdminNeo.Log("прозрение", ply, target, "")
		done(ply, "Зрение возвращено: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "cloak",
	permission = "cloak",
	minLevel = 70,
	usage = "<игрок>",
	desc = "Сделать игрока невидимым",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		pcall(function()
			target:SetColor(Color(255, 255, 255, 0))
			target:DrawShadow(false)
		end)

		target.AdminNeo_Cloaked = true
		AdminNeo.Log("невидимость", ply, target, "включена")
		done(ply, "Невидимость включена: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "uncloak",
	permission = "cloak",
	minLevel = 70,
	usage = "<игрок>",
	desc = "Снять невидимость",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		pcall(function()
			target:SetColor(Color(255, 255, 255, 255))
			target:DrawShadow(true)
		end)

		target.AdminNeo_Cloaked = nil
		AdminNeo.Log("невидимость", ply, target, "выключена")
		done(ply, "Невидимость снята: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "slap",
	permission = "slap",
	minLevel = 50,
	usage = "<игрок> [урон]",
	desc = "Шлёпнуть игрока (урон и отброс)",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local damage = math.Clamp(tonumber(rest) or 10, 0, 100)
		local attacker = IsValid(ply) and ply or target

		pcall(function()
			target:TakeDamage(damage, attacker, attacker)
		end)

		local direction = Vector(math.Rand(-1, 1), math.Rand(-1, 1), math.Rand(0.2, 1)):GetNormalized()
		pcall(function() target:SetVelocity(direction * 400) end)

		AdminNeo.Log("шлепок", ply, target, "урон " .. damage)
		done(ply, string.format("%s шлёпнут (урон %d)", target:Nick(), damage))
	end,
})

AdminNeo.RegisterCommand({
	name = "speed",
	aliases = { "ss" },
	permission = "speed",
	minLevel = 50,
	usage = "<игрок> [множитель]",
	desc = "Изменить скорость игрока (1 = обычная)",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local multiplier = math.Clamp(tonumber(rest) or 1, 0.1, 5)

		pcall(function()
			target:SetWalkSpeed(250 * multiplier)
			target:SetRunSpeed(500 * multiplier)
		end)

		AdminNeo.Log("скорость", ply, target, tostring(multiplier))
		done(ply, string.format("%s: скорость x%.1f", target:Nick(), multiplier))
	end,
})

AdminNeo.RegisterCommand({
	name = "send",
	permission = "send",
	minLevel = 50,
	usage = "<игрок> <второй игрок>",
	desc = "Отправить игрока к другому игроку",
	fn = function(ply, args)
		local first, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not first then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, first) then return fail(ply, "не хватает иммунитета над этой целью") end

		local second, _, err2 = AdminNeo.ParseSingleTarget(ply, rest)
		if not second then return fail(ply, err2 or "не указан второй игрок") end

		first.AdminNeo_ReturnPos = first:GetPos()

		pcall(function()
			first:SetPos(second:GetPos() + Vector(0, 0, 8))
			first:SetVelocity(vector_origin)
		end)

		AdminNeo.Log("отправка к игроку", ply, first, second:Nick())
		done(ply, string.format("%s отправлен к %s", first:Nick(), second:Nick()))
	end,
})
AdminNeo.RegisterCommand({
	name = "jailsize",
	permission = "jailzone",
	usage = "<полуширина> [высота]",
	desc = "Изменить размер зоны тюрьмы",
	fn = function(ply, args)
		if not IsValid(ply) then return end

		local half, height = string.match(string.Trim(args or ""), "^(%d+)%s*(%d*)")

		if not half then
			return fail(ply, "Использование: !jailsize <полуширина> [высота]")
		end

		AdminNeo.JailHalf = math.Clamp(tonumber(half) or 140, 32, 1024)

		if tonumber(height) then
			AdminNeo.JailHeight = math.Clamp(tonumber(height), 64, 1024)
		end

		AdminNeo.SaveJailSize()

		if AdminNeo.JailPos and AdminNeo.SetJailZone then
			local pos = AdminNeo.JailPos
			AdminNeo.SetJailZone(pos - Vector(AdminNeo.JailHalf, AdminNeo.JailHalf, -2), pos + Vector(AdminNeo.JailHalf, AdminNeo.JailHalf, AdminNeo.JailHeight))
		end

		for _, target in ipairs(player.GetAll()) do
			if target.AdminNeo_Jailed then
				pcall(AdminNeo.TeleportToJail, target)

				if AdminNeo.SendJailInfo then
					AdminNeo.SendJailInfo(target)
				end
			end
		end

		done(ply, string.format("Зона тюрьмы: %.0f x %.0f x %.0f", AdminNeo.JailHalf * 2, AdminNeo.JailHalf * 2, AdminNeo.JailHeight))
	end,
})

-- --------------------------------------------------------------------
--  sv_ulx_server.lua — серверные команды и голосования
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

local VOTE_TIME = 30

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

local function findMap(name)
	name = string.lower(string.Trim(name or ""))
	name = string.gsub(name, "%.bsp$", "")

	if name == "" then return nil end

	for _, mapFile in ipairs(file.Find("maps/*.bsp", "GAME")) do
		if string.lower(string.sub(mapFile, 1, -5)) == name then
			return name
		end
	end

	return nil
end

AdminNeo.RegisterCommand({
	name = "map",
	permission = "map",
	minLevel = 70,
	usage = "<карта>",
	desc = "Сменить карту",
	fn = function(ply, args)
		local map = findMap(args)

		if not map then
			return fail(ply, "Карта не найдена. Укажите имя файла без .bsp.")
		end

		AdminNeo.Log("смена карты", ply, nil, map)
		done(ply, "Смена карты: " .. map)

		timer.Simple(1, function()
			game.ChangeLevel(map)
		end)
	end,
})

AdminNeo.RegisterCommand({
	name = "cexec",
	permission = "cexec",
	minLevel = 90,
	usage = "<файл.cfg>",
	desc = "Выполнить конфиг из папки cfg",
	fn = function(ply, args)
		local name = string.lower(string.Trim(args or ""))

		if name == "" or #name > 64 or not string.match(name, "^[%w_%-%.]+$") then
			return fail(ply, "Укажите имя файла: !cexec server.cfg")
		end

		if not string.match(name, "%.cfg$") then
			name = name .. ".cfg"
		end

		if not file.Exists("cfg/" .. name, "GAME") then
			return fail(ply, "Файл не найден: cfg/" .. name)
		end

		game.ConsoleCommand("exec " .. name .. "\n")

		AdminNeo.Log("выполнение конфига", ply, nil, name)
		done(ply, "Выполнено: " .. name)
	end,
})

AdminNeo.RegisterCommand({
	name = "rcon",
	permission = "rcon",
	minLevel = 90,
	usage = "<команда>",
	desc = "Выполнить команду в консоли сервера",
	fn = function(ply, args)
		local command = string.Trim(args or "")

		if command == "" then
			return fail(ply, "Укажите команду: !rcon status")
		end
		if #command > 256 then
			return fail(ply, "Команда слишком длинная.")
		end

		game.ConsoleCommand(command .. "\n")

		AdminNeo.Log("rcon", ply, nil, command)
		done(ply, "Выполнено: " .. command)
	end,
})

AdminNeo.ActiveVote = nil

local function eligibleCount(excludeSteam)
	local count = 0

	for _, target in ipairs(player.GetAll()) do
		if target:SteamID64() ~= excludeSteam then
			count = count + 1
		end
	end

	return count
end

function AdminNeo.FinishVote(pass)
	local vote = AdminNeo.ActiveVote
	if not vote then return end

	AdminNeo.ActiveVote = nil
	timer.Remove("AdminNeo_VoteTick")

	if not pass then
		AdminNeo.SayToAll("[ГОЛОСОВАНИЕ] Не прошло: " .. vote.title, C.ErrorColor)
		AdminNeo.Log("голосование провалено", nil, nil, vote.title)
		return
	end

	AdminNeo.SayToAll("[ГОЛОСОВАНИЕ] Принято: " .. vote.title, C.SuccessColor)
	AdminNeo.Log("голосование принято", nil, nil, vote.title)

	if vote.kind == "map" then
		game.ChangeLevel(vote.payload.map)
	elseif vote.kind == "kick" then
		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == vote.payload.steamid then
				target:Kick("Кикнут по голосованию.")
			end
		end
	elseif vote.kind == "ban" then
		AdminNeo.AddBan(nil, vote.payload.steamid, vote.payload.name or "", vote.payload.minutes or 0, "Голосование")

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == vote.payload.steamid then
				target:Kick("Забанен по голосованию.")
			end
		end
	end
end

local function countVotes(vote, value)
	local count = 0

	for _, choice in pairs(vote.votes) do
		if choice == value then
			count = count + 1
		end
	end

	return count
end

local function startVote(starter, kind, payload, title, excludeSteam)
	if AdminNeo.ActiveVote then
		return false, "Голосование уже идёт."
	end

	local eligible = eligibleCount(excludeSteam)
	if eligible < 2 then
		return false, "Слишком мало игроков для голосования."
	end

	AdminNeo.ActiveVote = {
		kind = kind,
		payload = payload,
		title = title,
		starter = IsValid(starter) and starter:SteamID64() or "CONSOLE",
		starterName = IsValid(starter) and starter:Nick() or "КОНСОЛЬ",
		votes = {},
		needed = math.floor(eligible / 2) + 1,
		eligible = eligible,
		ends = CurTime() + VOTE_TIME,
	}

	AdminNeo.SayToAll(string.format("[ГОЛОСОВАНИЕ] %s (%d сек). !vote — за, !novote — против.", title, VOTE_TIME), C.AccentColor)
	AdminNeo.Log("голосование", starter, nil, title)

	timer.Create("AdminNeo_VoteTick", 1, 0, function()
		local active = AdminNeo.ActiveVote
		if not active then
			timer.Remove("AdminNeo_VoteTick")
			return
		end

		if CurTime() >= active.ends then
			AdminNeo.FinishVote(false)
		end
	end)

	return true
end

local function voteCooldown(ply, key, seconds)
	if not IsValid(ply) then return false end

	local now = CurTime()
	ply.AdminNeo_VoteCooldowns = ply.AdminNeo_VoteCooldowns or {}

	local last = ply.AdminNeo_VoteCooldowns[key] or 0
	if now - last < seconds then
		return true, math.ceil(seconds - (now - last))
	end

	ply.AdminNeo_VoteCooldowns[key] = now
	return false
end

AdminNeo.RegisterCommand({
	name = "vote",
	usage = "",
	desc = "Голос «за» в текущем голосовании",
	fn = function(ply)
		if not IsValid(ply) then return end

		local vote = AdminNeo.ActiveVote
		if not vote then return fail(ply, "Сейчас нет голосования.") end
		if vote.payload.steamid == ply:SteamID64() then
			return fail(ply, "Вы не можете голосовать в этом голосовании.")
		end

		vote.votes[ply:SteamID64()] = true
		done(ply, "Голос за принят.")

		if countVotes(vote, true) >= vote.needed then
			AdminNeo.FinishVote(true)
		end
	end,
})

AdminNeo.RegisterCommand({
	name = "novote",
	usage = "",
	desc = "Голос «против» в текущем голосовании",
	fn = function(ply)
		if not IsValid(ply) then return end

		local vote = AdminNeo.ActiveVote
		if not vote then return fail(ply, "Сейчас нет голосования.") end
		if vote.payload.steamid == ply:SteamID64() then
			return fail(ply, "Вы не можете голосовать в этом голосовании.")
		end

		vote.votes[ply:SteamID64()] = false
		done(ply, "Голос против принят.")
	end,
})

AdminNeo.RegisterCommand({
	name = "votemap",
	permission = "votemap",
	minLevel = 0,
	usage = "<карта>",
	desc = "Голосование за смену карты",
	fn = function(ply, args)
		if IsValid(ply) then
			local blocked, left = voteCooldown(ply, "votemap", 180)
			if blocked then
				return fail(ply, "Подождите " .. left .. " сек. перед новым голосованием.")
			end
		end

		local map = findMap(args)
		if not map then
			return fail(ply, "Карта не найдена. Укажите имя файла без .bsp.")
		end

		local ok, err = startVote(ply, "map", { map = map }, "Сменить карту на " .. map .. "?", nil)
		if not ok then return fail(ply, err) end
	end,
})

AdminNeo.RegisterCommand({
	name = "votekick",
	permission = "votekick",
	minLevel = 0,
	usage = "<игрок>",
	desc = "Голосование за кик игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if IsValid(ply) and target == ply then return fail(ply, "Нельзя голосовать за себя.") end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		if IsValid(ply) then
			local blocked, left = voteCooldown(ply, "votekick", 300)
			if blocked then
				return fail(ply, "Подождите " .. left .. " сек. перед новым голосованием.")
			end
		end

		local ok, startErr = startVote(ply, "kick", {
			steamid = target:SteamID64(),
			name = target:Nick(),
		}, "Кикнуть " .. target:Nick() .. "?", target:SteamID64())

		if not ok then return fail(ply, startErr) end
	end,
})

AdminNeo.RegisterCommand({
	name = "voteban",
	permission = "voteban",
	minLevel = 70,
	usage = "<игрок> [минуты]",
	desc = "Голосование за бан игрока",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if IsValid(ply) and target == ply then return fail(ply, "Нельзя голосовать за себя.") end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		if IsValid(ply) then
			local blocked, left = voteCooldown(ply, "voteban", 300)
			if blocked then
				return fail(ply, "Подождите " .. left .. " сек. перед новым голосованием.")
			end
		end

		local minutes = math.Clamp(tonumber(rest) or 0, 0, C.MaxBanMinutes)

		local ok, startErr = startVote(ply, "ban", {
			steamid = target:SteamID64(),
			name = target:Nick(),
			minutes = minutes,
		}, string.format("Забанить %s (%s)?", target:Nick(), AdminNeo.FormatDuration(minutes * 60)), target:SteamID64())

		if not ok then return fail(ply, startErr) end
	end,
})

-- --------------------------------------------------------------------
--  sv_ulib_compat.lua — эмуляция ULib UCL (если настоящей нет)
-- --------------------------------------------------------------------

if not (ULib and ULib.ucl and isfunction(ULib.ucl.query)) then

AdminNeo = AdminNeo or {}


local C = AdminNeo.Config

ULib = ULib or {}
local U = ULib

U.ucl = U.ucl or {}
local ucl = U.ucl

AdminNeo.AccessRegistry = AdminNeo.AccessRegistry or {}
AdminNeo.SayCommands = AdminNeo.SayCommands or {}

U.HOOK_UCLCHANGED = U.HOOK_UCLCHANGED or "ULibUCLChanged"

local ACCESS_ALIAS = {
	adduser = "setgroup",
	adduserid = "setgroup",
	removeuser = "setgroup",
	removeuserid = "setgroup",
	addgroup = "groups",
	removegroup = "groups",
	renamegroup = "groups",
	groupallow = "groups",
	groupdeny = "groups",
}

local function normalizeAccess(access)
	if type(access) ~= "string" then return access end

	local key = string.lower(access)
	key = string.gsub(key, "^ulx%s+", "")
	key = string.gsub(key, "%s+", "_")

	return ACCESS_ALIAS[key] or key
end

function ucl.query(ply, access)
	if type(access) ~= "string" then return false end

	local key = normalizeAccess(access)

	if AdminNeo.HasPermission(ply, key) then
		return true
	end

	local registry = AdminNeo.AccessRegistry[access] or AdminNeo.AccessRegistry[key]

	if registry and IsValid(ply) then
		local group = AdminNeo.Groups[registry.group]
		if group and AdminNeo.GetLevel(ply) >= group.level then
			return true
		end
	end

	return false
end

function ucl.registerAccess(access, group, desc, category)
	AdminNeo.AccessRegistry[access] = {
		group = group or "superadmin",
		desc = desc or "",
		category = category or "",
	}
end

function ucl.addUser(id, allow, deny, group)
	id = tostring(id or "")
	if id == "" then return false end

	if group and AdminNeo.Groups[group] then
		AdminNeo.SavePlayerGroup(id, group, 0, "")
	end

	local access = AdminNeo.UserAccess[id]
	local allowList = {}
	local denyList = {}

	for perm in pairs(access and access.allow or {}) do allowList[#allowList + 1] = perm end
	for perm in pairs(access and access.deny or {}) do denyList[#denyList + 1] = perm end

	for perm in pairs(allow or {}) do allowList[#allowList + 1] = perm end
	for perm in pairs(deny or {}) do denyList[#denyList + 1] = perm end

	AdminNeo.SetUserAccess(id, "", allowList, denyList)
	hook.Call(U.HOOK_UCLCHANGED)
	return true
end

function ucl.removeUser(id)
	id = tostring(id or "")
	if id == "" then return false end

	AdminNeo.ClearPlayerGroup(id)
	AdminNeo.SetUserAccess(id, "", {}, {})
	hook.Call(U.HOOK_UCLCHANGED)
	return true
end

function ucl.addGroup(name, allow, inherits)
	name = string.lower(tostring(name or ""))
	if name == "" or AdminNeo.Groups[name] then return false end

	local perms = {}

	for perm in pairs(allow or {}) do
		perms[#perms + 1] = perm
	end

	local saved = AdminNeo.SaveGroupDefinition(name, {
		create = true,
		title = name,
		level = 0,
		inherits = inherits or "",
		perms = perms,
		denies = {},
	})

	hook.Call(U.HOOK_UCLCHANGED)
	return saved
end

function ucl.removeGroup(name)
	name = string.lower(tostring(name or ""))
	if not AdminNeo.Groups[name] then return false end

	if AdminNeo.RemoveGroupFromTeams then
		AdminNeo.RemoveGroupFromTeams(name)
	end

	AdminNeo.ReassignGroup(name, C.DefaultGroup)
	AdminNeo.DeleteGroupDefinition(name)

	hook.Call(U.HOOK_UCLCHANGED)
	return true
end

local function changeGroupPermission(groupName, access, kind)
	local group = AdminNeo.Groups[string.lower(tostring(groupName or ""))]
	if not group then return false end

	local perm = normalizeAccess(access)
	if not AdminNeo.IsKnownPermission(perm) then return false end

	local allowSet = {}
	local denySet = {}

	for _, entry in ipairs(group.perms or {}) do allowSet[entry] = true end
	for _, entry in ipairs(group.denies or {}) do denySet[entry] = true end

	if kind == "allow" then
		allowSet[perm] = true
		denySet[perm] = nil
	else
		denySet[perm] = true
		allowSet[perm] = nil
	end

	local perms, denies = {}, {}

	for entry in pairs(allowSet) do perms[#perms + 1] = entry end
	for entry in pairs(denySet) do denies[#denies + 1] = entry end

	AdminNeo.SaveGroupDefinition(group.name, { perms = perms, denies = denies })
	hook.Call(U.HOOK_UCLCHANGED)
	return true
end

function ucl.groupAllow(name, access)
	return changeGroupPermission(name, access, "allow")
end

function ucl.groupDeny(name, access)
	return changeGroupPermission(name, access, "deny")
end

function ucl.userAllow(id, access)
	id = tostring(id or "")
	if id == "" then return false end

	local perm = normalizeAccess(access)
	if not AdminNeo.IsKnownPermission(perm) then return false end

	local allow = AdminNeo.UserAccessList(id, "allow")
	local deny = AdminNeo.UserAccessList(id, "deny")
	local allowSet = {}
	local denySet = {}

	for _, entry in ipairs(allow) do allowSet[entry] = true end
	for _, entry in ipairs(deny) do denySet[entry] = true end

	allowSet[perm] = true
	denySet[perm] = nil

	local newAllow, newDeny = {}, {}

	for entry in pairs(allowSet) do newAllow[#newAllow + 1] = entry end
	for entry in pairs(denySet) do newDeny[#newDeny + 1] = entry end

	AdminNeo.SetUserAccess(id, "", newAllow, newDeny)
	hook.Call(U.HOOK_UCLCHANGED)
	return true
end

function ucl.userDeny(id, access)
	id = tostring(id or "")
	if id == "" then return false end

	local perm = normalizeAccess(access)
	if not AdminNeo.IsKnownPermission(perm) then return false end

	local allow = AdminNeo.UserAccessList(id, "allow")
	local deny = AdminNeo.UserAccessList(id, "deny")
	local allowSet = {}
	local denySet = {}

	for _, entry in ipairs(allow) do allowSet[entry] = true end
	for _, entry in ipairs(deny) do denySet[entry] = true end

	denySet[perm] = true
	allowSet[perm] = nil

	local newAllow, newDeny = {}, {}

	for entry in pairs(allowSet) do newAllow[#newAllow + 1] = entry end
	for entry in pairs(denySet) do newDeny[#newDeny + 1] = entry end

	AdminNeo.SetUserAccess(id, "", newAllow, newDeny)
	hook.Call(U.HOOK_UCLCHANGED)
	return true
end

function U.getUserGroup(ply)
	if IsValid(ply) then
		return AdminNeo.GetGroupName(ply)
	end

	local record = type(ply) == "string" and AdminNeo.PlayerGroups[ply]
	return record and record.group or C.DefaultGroup
end

function U.getUsers()
	local users = {}

	for steamid, record in pairs(AdminNeo.PlayerGroups) do
		local access = AdminNeo.UserAccess and AdminNeo.UserAccess[steamid]

		users[steamid] = {
			group = record.group,
			name = record.name or "",
			allow = access and access.allow or {},
			deny = access and access.deny or {},
		}
	end

	return users
end

function U.getUser(id)
	id = tostring(id or "")
	if id == "" then return nil, nil end

	local users = U.getUsers()
	if users[id] then
		return id, users[id]
	end

	local lower = string.lower(id)

	for steamid, user in pairs(users) do
		if user.name and string.lower(user.name) == lower then
			return steamid, user
		end
	end

	return nil, nil
end

function U.getPlayersWithAccess(access)
	local list = {}

	for _, target in ipairs(player.GetAll()) do
		if AdminNeo.HasPermission(target, normalizeAccess(access)) then
			list[#list + 1] = target
		end
	end

	return list
end

function U.tsay(ply, msg)
	if not IsValid(ply) then return false end

	AdminNeo.Notify(ply, tostring(msg or ""), C.AccentColor)
	return true
end

function U.tsayError(ply, msg)
	if not IsValid(ply) then return false end

	AdminNeo.Notify(ply, tostring(msg or ""), C.ErrorColor)
	return true
end

function U.kick(ply, reason)
	if not IsValid(ply) then return false end

	ply:Kick(tostring(reason or "Кикнут администратором."))
	return true
end

function U.ban(ply, time, reason)
	if not IsValid(ply) then return false end

	local seconds = tonumber(time) or 0
	local minutes = seconds > 0 and (seconds / 60) or 0
	local record = AdminNeo.AddBan(nil, ply:SteamID64(), ply:Nick(), minutes, tostring(reason or ""))

	ply:Kick(AdminNeo.BanMessage(record))
	return true
end

function U.getBans()
	local bans = {}

	for _, ban in ipairs(AdminNeo.Bans) do
		local active = ban.lifted_at == 0 and (ban.expires == 0 or ban.expires > os.time())

		if active then
			bans[ban.steamid] = {
				steamid = ban.steamid,
				name = ban.name,
				nick = ban.name,
				reason = ban.reason,
				admin = ban.admin_name,
				time = ban.expires,
				unban_time = ban.expires,
			}
		end
	end

	return bans
end

function U.unban(steamid)
	local lifted = false

	for _, record in ipairs(AdminNeo.Bans) do
		if record.steamid == steamid and record.lifted_at == 0 then
			AdminNeo.LiftBan(record, nil, "ULib.unban")
			lifted = true
		end
	end

	return lifted
end

function U.addSayCommand(command, fn)
	if type(command) ~= "string" or not isfunction(fn) then return false end

	AdminNeo.SayCommands[string.lower(command)] = fn
	return true
end

local function rebuildViews()
	ucl.groups = {}

	for name, group in pairs(AdminNeo.Groups) do
		ucl.groups[name] = {
			allow = group.resolved or {},
			deny = group.resolvedDenies or {},
			inherits = group.inherits and { group.inherits } or {},
			level = group.level,
		}
	end

	ucl.users = U.getUsers()
end

hook.Add("InitPostEntity", "AdminNeo_ULibViews", rebuildViews)
timer.Create("AdminNeo_ULibViews", 5, 0, rebuildViews)
rebuildViews()

ulx = ulx or {}

if not ulx.msg then
	function ulx.msg(ply, ...)
		local parts = {}

		for index = 1, select("#", ...) do
			parts[#parts + 1] = tostring(select(index, ...))
		end

		AdminNeo.Notify(ply, table.concat(parts, " "), C.AccentColor)
	end
end

if not ulx.log then
	function ulx.log(text)
		AdminNeo.Log("ulx", nil, nil, tostring(text))
	end
end

ulx.categories = ulx.categories or {}
ulx.commands = ulx.commands or {}

function ulx.command(category, command, fn, argsString, access, ...)
	if type(command) ~= "string" or not isfunction(fn) then return false end

	category = tostring(category or "ULX")
	access = tostring(access or command)
	local help = select(1, ...)
	help = help ~= nil and tostring(help) or command

	ulx.categories[category] = true

	ulx.commands[command] = {
		cmd = command,
		category = category,
		access = access,
		help = help,
	}

	AdminNeo.AccessRegistry[access] = AdminNeo.AccessRegistry[access] or {
		group = "superadmin",
		desc = help,
		category = category,
	}

	local name = string.lower(string.gsub(command, "^ulx%s+", ""))
	if name == "" or AdminNeo.Commands[name] then return true end

	AdminNeo.RegisterCommand({
		name = name,
		permission = access,
		usage = tostring(argsString or ""),
		desc = help,
		fn = function(ply, argsString2)
			local words = {}

			for word in string.gmatch(tostring(argsString2 or ""), "%S+") do
				words[#words + 1] = word
			end

			return fn(ply, unpack(words))
		end,
	})

	return true
end

if not ulx.addSayCommand then
	function ulx.addSayCommand(command, fn)
		if type(command) ~= "string" or not isfunction(fn) then return false end

		AdminNeo.SayCommands[string.lower(command)] = fn
		return true
	end
end

end
