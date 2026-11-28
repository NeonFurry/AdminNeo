AdminNeo = AdminNeo or {}

util.AddNetworkString("AdminNeo_OpenMenu")
util.AddNetworkString("AdminNeo_MenuData")
util.AddNetworkString("AdminNeo_MenuRequest")
util.AddNetworkString("AdminNeo_MenuAction")
util.AddNetworkString("AdminNeo_GroupEdit")

function AdminNeo.BuildMenuData(ply)
	local data = {
		players = {},
		groups = {},
		bans = {},
		logs = {},
		teams = {},
		teamDefaults = AdminNeo.TeamDefaults,
		teamKeys = AdminNeo.TeamKeys,
		allPerms = AdminNeo.AllPermissions(),
		permCatalog = AdminNeo.PermissionCatalog and AdminNeo.PermissionCatalog() or {},
		serverSettings = AdminNeo.HasPermission(ply, "settings") and AdminNeo.SettingsForMenu and AdminNeo.SettingsForMenu() or {},
		motd = AdminNeo.HasPermission(ply, "motd") and AdminNeo.MotdForMenu and AdminNeo.MotdForMenu() or {},
		cleanup = AdminNeo.HasPermission(ply, "cleanup") and AdminNeo.CleanupList and AdminNeo.CleanupList() or {},
		prefs = AdminNeo.Prefs and AdminNeo.Prefs(ply) or {},
		loadouts = AdminNeo.Loadouts or {},
		loadoutReplace = AdminNeo.LoadoutReplace ~= false,
		jailed = AdminNeo.GetJailedList and AdminNeo.GetJailedList() or {},
		adminBase = AdminNeo.AdminBaseForMenu and AdminNeo.AdminBaseForMenu() or {},
		silentConsole = AdminNeo.SilentConsole and true or false,
		me = { perms = {}, wildcard = false },
	}

	for _, target in ipairs(player.GetAll()) do
		local group = AdminNeo.GetGroup(target)
		local allowed = AdminNeo.CanTarget(ply, target)
		local color = group and group.color or Color(200, 200, 200)
		local team = AdminNeo.GetTeamForGroup(AdminNeo.GetGroupName(target))

		data.players[#data.players + 1] = {
			steamid = target:SteamID64(),
			name = target:Nick(),
			group = group and group.title or "?",
			groupName = group and group.name or "?",
			color = { color.r, color.g, color.b },
			level = group and group.level or 0,
			ping = target:Ping(),
			alive = target:Alive() and true or false,
			staff = AdminNeo.IsStaff(target),
			canTarget = allowed and true or false,
			isSelf = (target == ply),
			team = team and team.name or "",
			allow = AdminNeo.UserAccessList(target:SteamID64(), "allow"),
			deny = AdminNeo.UserAccessList(target:SteamID64(), "deny"),
		}
	end

	for _, group in ipairs(AdminNeo.SortedGroups()) do
		local own = {}
		for _, perm in ipairs(group.perms or {}) do
			own[perm] = true
		end

		local color = group.color or Color(200, 200, 200)
		local team = AdminNeo.GetTeamForGroup(group.name)

		data.groups[#data.groups + 1] = {
			name = group.name,
			title = group.title,
			level = group.level,
			perms = AdminNeo.PermissionList(group),
			count = AdminNeo.CountPermissions(group),
			inherits = group.inherits or "",
			team = team and team.name or "",
			denies = AdminNeo.CountDeniedPermissions(group),
			denyList = AdminNeo.DeniedPermissionList(group),
			wildcard = (group.resolved and group.resolved["*"]) and true or false,
			color = { color.r, color.g, color.b },
			own = own,
		}
	end

	for _, team in ipairs(AdminNeo.Teams or {}) do
		data.teams[#data.teams + 1] = {
			name = team.name,
			index = team.index or 0,
			color = { team.color[1], team.color[2], team.color[3] },
			groups = team.groups or {},
			values = team.values or {},
		}
	end

	if AdminNeo.HasPermission(ply, "bans") then
		for _, record in ipairs(AdminNeo.GetOnlineBans()) do
			data.bans[#data.bans + 1] = {
				id = record.id,
				steamid = record.steamid,
				name = record.name or "",
				reason = record.reason or "",
				expires = record.expires,
				admin = record.admin_name or "",
				created = record.created,
			}
		end
	end

	if AdminNeo.HasPermission(ply, "logs") then
		for _, record in ipairs(AdminNeo.FetchLogRecords(40)) do
			data.logs[#data.logs + 1] = record
		end
	end

	local meGroup = AdminNeo.GetGroup(ply)
	data.me = {
		name = ply:Nick(),
		group = AdminNeo.GetGroupName(ply),
		level = AdminNeo.GetLevel(ply),
		title = meGroup and meGroup.title or "?",
		owner = AdminNeo.IsOwner(ply) and true or false,
		wildcard = (meGroup and meGroup.resolved and meGroup.resolved["*"]) and true or false,
		perms = {},
	}

	if meGroup and meGroup.resolved then
		for perm in pairs(meGroup.resolved) do
			data.me.perms[perm] = true
		end
	end

	return data
end

function AdminNeo.SendMenuData(ply)
	if not IsValid(ply) or not AdminNeo.IsStaff(ply) then return end

	local ok, encoded = pcall(function()
		return util.TableToJSON(AdminNeo.BuildMenuData(ply)) or "{}"
	end)

	if not ok then
		MsgN("[AdminNeo] Ошибка данных меню: " .. tostring(encoded))
		return
	end

	net.Start("AdminNeo_MenuData")
		net.WriteString(encoded)
	net.Send(ply)
end

function AdminNeo.OpenMenuFor(ply)
	if not IsValid(ply) then return false end
	if not AdminNeo.IsStaff(ply) then
		AdminNeo.Notify(ply, "Меню доступно только администрации.", AdminNeo.Config.ErrorColor)
		return false
	end

	net.Start("AdminNeo_OpenMenu")
	net.Send(ply)

	return true
end

net.Receive("AdminNeo_MenuRequest", function(_, ply)
	if not IsValid(ply) then return end

	local staff = AdminNeo.IsStaff and AdminNeo.IsStaff(ply) or false

	if not staff then
		for _, perm in ipairs({ "kick", "ban", "jail", "jailzone", "banpos", "groups", "logs", "bans", "settings", "loadout", "abase", "cleanup", "motd", "userallow" }) do
			if AdminNeo.HasPermission(ply, perm) then
				staff = true
				break
			end
		end
	end

	if not staff then
		if AdminNeo.Notify then
			AdminNeo.Notify(ply, "Нет доступа к админ-меню.", AdminNeo.Config.ErrorColor)
		end

		return
	end

	AdminNeo.SendMenuData(ply)
end)

net.Receive("AdminNeo_MenuAction", function(_, ply)
	if not IsValid(ply) then return end

	local command = net.ReadString()
	local target = net.ReadString()
	local extra = net.ReadString()

	if #command > 32 or #target > 64 or #extra > 160 then return end
	if not AdminNeo.GetCommand(command) then return end

	local args = target
	if extra ~= "" then
		args = (args ~= "" and (args .. " ") or "") .. extra
	end

	AdminNeo.RunCommand(ply, command, args, "menu")
	AdminNeo.SendMenuData(ply)
end)

local function groupFail(ply, text)
	AdminNeo.Notify(ply, text, AdminNeo.Config.ErrorColor)
end

local function sanitizeGroupName(value)
	value = string.lower(tostring(value or ""))
	if #value < 2 or #value > 24 then return nil end
	if not string.match(value, "^[%w_%-]+$") then return nil end
	return value
end

local function sanitizeColor(value)
	local color = { 200, 200, 200 }

	if istable(value) then
		color[1] = math.Clamp(math.floor(tonumber(value[1]) or 200), 0, 255)
		color[2] = math.Clamp(math.floor(tonumber(value[2]) or 200), 0, 255)
		color[3] = math.Clamp(math.floor(tonumber(value[3]) or 200), 0, 255)
	end

	return color
end

local function filterPerms(list, group)
	local allowed = {}
	local valid = {}

	for _, perm in ipairs(AdminNeo.AllPermissions()) do
		valid[perm] = true
	end

	if group and group.resolved and group.resolved["*"] then
		valid["*"] = true
	end

	if istable(list) then
		for _, perm in ipairs(list) do
			perm = tostring(perm)
			if valid[perm] then
				allowed[#allowed + 1] = perm
			end
		end
	end

	return allowed
end

net.Receive("AdminNeo_GroupEdit", function(_, ply)
	if not IsValid(ply) then return end
	if not AdminNeo.HasPermission(ply, "groups") then
		return groupFail(ply, "Недостаточно прав для работы с группами.")
	end

	local raw = net.ReadString()
	if #raw > 6000 then return end

	local payload = util.JSONToTable(raw or "")
	if not istable(payload) then return end

	local action = payload.action or "update"

	if AdminNeo.SnapshotRights then
		AdminNeo.SnapshotRights("перед изменением прав: " .. tostring(payload.group or payload.name or "?"))
	end

	local actorLevel = AdminNeo.GetLevel(ply)
	local isOwner = AdminNeo.IsOwner(ply)
	local maxLevel = isOwner and 100 or 99

	if action == "create" then
		local name = sanitizeGroupName(payload.name)
		if not name then
			return groupFail(ply, "Код группы: 2–24 символа, латиница, цифры, _ и -.")
		end
		if AdminNeo.Groups[name] then
			return groupFail(ply, "Группа с таким кодом уже существует.")
		end

		local level = math.Clamp(math.floor(tonumber(payload.level) or 0), 0, maxLevel)
		if actorLevel > 0 and level >= actorLevel and not isOwner then
			level = math.Clamp(actorLevel - 1, 0, maxLevel)
		end

		local inherits = tostring(payload.inherits or "")
		if inherits ~= "" and not AdminNeo.Groups[inherits] then
			inherits = ""
		end

		local title = AdminNeo.CleanText(payload.title or name, 32)
		if title == "" then title = name end

		local saved, reason = AdminNeo.SaveGroupDefinition(name, {
			create = true,
			title = title,
			level = level,
			color = sanitizeColor(payload.color),
			inherits = inherits,
			perms = {},
		})

		if not saved then
			return groupFail(ply, reason or "Не удалось создать группу.")
		end

	pcall(AdminNeo.SetGroupTeam, name, tostring(payload.team or ""))
		AdminNeo.Log("создание группы", ply, nil, string.format("%s | уровень %d", name, level))
		AdminNeo.Notify(ply, string.format("Группа %s создана (уровень %d).", name, level), AdminNeo.Config.SuccessColor)
		AdminNeo.SendMenuData(ply)
		return
	end

	if action == "delete" then
		local name = tostring(payload.group or "")
		local group = AdminNeo.Groups[name]
		if not group then return end

		if name == AdminNeo.Config.DefaultGroup then
			return groupFail(ply, "Базовую группу удалить нельзя.")
		end
		if group.level >= actorLevel and not isOwner then
			return groupFail(ply, "Нельзя удалить группу своего уровня или выше.")
		end
		if group.name == (AdminNeo.Config.OwnerGroupName or "owner") and not isOwner then
			return groupFail(ply, "Группу владельца удалить нельзя.")
		end

		AdminNeo.ReassignGroup(name, AdminNeo.Config.DefaultGroup)
		AdminNeo.RemoveGroupFromTeams(name)
		AdminNeo.DeleteGroupDefinition(name)
		AdminNeo.Log("удаление группы", ply, nil, name)
		AdminNeo.Notify(ply, string.format("Группа %s удалена, игроки переведены в %s.", name, AdminNeo.Config.DefaultGroup), AdminNeo.Config.SuccessColor)
		AdminNeo.SendMenuData(ply)
		return
	end

	local name = tostring(payload.group or "")
	local group = AdminNeo.Groups[name]
	if not group then return end

	if group.level >= actorLevel and not isOwner then
		return groupFail(ply, "Нельзя менять группу своего уровня или выше.")
	end
	if group.name == (AdminNeo.Config.OwnerGroupName or "owner") and not isOwner then
		return groupFail(ply, "Группу владельца менять нельзя.")
	end

	local level = math.Clamp(math.floor(tonumber(payload.level) or group.level), 0, maxLevel)
	if actorLevel > 0 and level >= actorLevel and not isOwner then
		level = math.Clamp(actorLevel - 1, 0, maxLevel)
	end

	local inherits = tostring(payload.inherits or "")
	if inherits == name or (inherits ~= "" and not AdminNeo.Groups[inherits]) then
		inherits = ""
	end

	local title = AdminNeo.CleanText(payload.title or group.title, 32)
	if title == "" then title = group.title end

	local allowed = filterPerms(payload.perms, group)

	local saved, reason = AdminNeo.SaveGroupDefinition(name, {
		title = title,
		level = level,
		color = sanitizeColor(payload.color),
		inherits = inherits,
		perms = allowed,
	})

	if not saved then
		return groupFail(ply, reason or "Не удалось сохранить группу.")
	end

	pcall(AdminNeo.SetGroupTeam, name, tostring(payload.team or ""))
	AdminNeo.Log("изменение группы", ply, nil, string.format("%s | уровень %d | прав %d", name, level, #allowed))
	AdminNeo.Notify(ply, string.format("Группа %s сохранена: уровень %d, прав %d.", name, level, #allowed), AdminNeo.Config.SuccessColor)
	if IsValid(ply) and AdminNeo.GetGroupName(ply) == name and not AdminNeo.HasPermission(ply, "groups") then
		AdminNeo.Notify(ply, "Вы сняли с себя право groups. Вернуть: !backup restore latest (или adminneo_backup_restore в консоли сервера).", AdminNeo.Config.ErrorColor, true)
	end

	AdminNeo.SendMenuData(ply)
end)

AdminNeo.RegisterCommand({
	name = "anmenu",
	usage = "",
	desc = "Открыть меню администратора",
	fn = function(ply)
		if not IsValid(ply) then return end
		AdminNeo.OpenMenuFor(ply)
	end,
})
