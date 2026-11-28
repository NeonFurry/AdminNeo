-- ======================================================================
--  AdminNeo — контент
--  Команды, лоадауты, MOTD, бэкапы и DarkRP.
--
--  Разделы: sv_teams, sv_loadout, sv_motd, sv_backup, sv_darkrp
-- ======================================================================

-- --------------------------------------------------------------------
--  sv_teams.lua — команды (jobs)
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.Teams = AdminNeo.Teams or {}
AdminNeo.TeamByGroup = AdminNeo.TeamByGroup or {}

local C = AdminNeo.Config
local TEAM = team

util.AddNetworkString("AdminNeo_TeamEdit")
util.AddNetworkString("AdminNeo_Teams")

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

local function toColor(value)
	local r, g, b = 220, 220, 220

	if IsColor(value) then
		r, g, b = value.r, value.g, value.b
	elseif istable(value) then
		r = tonumber(value[1]) or tonumber(value.r) or 220
		g = tonumber(value[2]) or tonumber(value.g) or 220
		b = tonumber(value[3]) or tonumber(value.b) or 220
	end

	return {
		math.Clamp(math.floor(r), 0, 255),
		math.Clamp(math.floor(g), 0, 255),
		math.Clamp(math.floor(b), 0, 255),
	}
end

function AdminNeo.GetTeamByName(name)
	name = tostring(name or "")

	for _, team in ipairs(AdminNeo.Teams) do
		if team.name == name then
			return team
		end
	end

	return nil
end

function AdminNeo.SanitizeTeamValues(values)
	local clean = {}
	if not istable(values) then return clean end

	for _, key in ipairs(AdminNeo.TeamKeys) do
		local raw = values[key]
		local def = AdminNeo.TeamDefaults[key]

		if key == "model" then
			local model = AdminNeo.CleanText(raw or "", 128)
			if model ~= "" then
				clean.model = model
			end
		elseif raw ~= nil and raw ~= "" then
			local number = tonumber(raw)
			if number then
				if def then
					number = math.Clamp(number, def[2], def[3])
				end
				clean[key] = number
			end
		end
	end

	return clean
end

function AdminNeo.SanitizeTeamGroups(list)
	local out = {}
	local seen = {}

	if not istable(list) then return out end

	for _, name in ipairs(list) do
		name = string.lower(tostring(name))

		if AdminNeo.Groups[name] and not seen[name] then
			seen[name] = true
			out[#out + 1] = name
		end
	end

	return out
end

function AdminNeo.BuildTeamIndex()
	AdminNeo.TeamByGroup = {}

	local taken = {}
	local ours = AdminNeo.TeamOwnIndexes or {}

	for index in pairs(TEAM.GetAllTeams() or {}) do
		if not ours[index] then
			taken[index] = true
		end
	end

	local nextIndex = C.TeamIndexBase
	local ownIndexes = {}

	for _, entry in ipairs(AdminNeo.Teams) do
		while taken[nextIndex] do
			nextIndex = nextIndex + 1
		end

		entry.index = nextIndex
		taken[nextIndex] = true
		ownIndexes[nextIndex] = true

		for _, groupName in ipairs(entry.groups or {}) do
			AdminNeo.TeamByGroup[groupName] = entry
		end
	end

	AdminNeo.TeamOwnIndexes = ownIndexes
end

function AdminNeo.GetTeamForGroup(groupName)
	if not groupName or not AdminNeo.TeamByGroup then return nil end
	return AdminNeo.TeamByGroup[groupName]
end

function AdminNeo.GetPlayerTeam(ply)
	if not IsValid(ply) then return nil end

	local team = AdminNeo.GetTeamForGroup(AdminNeo.GetGroupName(ply))
	if team then return team end

	if AdminNeo.IsOwner(ply) then
		local record = AdminNeo.PlayerGroups[ply:SteamID64()]
		if record and record.group then
			team = AdminNeo.GetTeamForGroup(record.group)
			if team then return team end
		end

		if isfunction(ply.GetUserGroup) then
			team = AdminNeo.GetTeamForGroup(ply:GetUserGroup())
			if team then return team end
		end
	end

	return nil
end

function AdminNeo.AssignTeamGroups(team, groups)
	local set = {}

	for _, groupName in ipairs(groups) do
		set[groupName] = true
	end

	for _, other in ipairs(AdminNeo.Teams) do
		if other ~= team then
			local kept = {}

			for _, groupName in ipairs(other.groups or {}) do
				if not set[groupName] then
					kept[#kept + 1] = groupName
				end
			end

			other.groups = kept
		end
	end

	team.groups = groups
end

function AdminNeo.SetGroupTeam(groupName, teamName)
	if not AdminNeo.Groups[groupName] then return false end

	local target = nil

	if teamName and teamName ~= "" then
		target = AdminNeo.GetTeamByName(teamName)
		if not target then return false end
	end

	local current = AdminNeo.TeamByGroup and AdminNeo.TeamByGroup[groupName] or nil
	if (current and current.name or "") == (target and target.name or "") then
		return true
	end

	for _, team in ipairs(AdminNeo.Teams) do
		local kept = {}

		for _, name in ipairs(team.groups or {}) do
			if name ~= groupName then
				kept[#kept + 1] = name
			end
		end

		team.groups = kept
	end

	if target then
		target.groups[#target.groups + 1] = groupName
	end

	AdminNeo.SaveTeams()
	AdminNeo.RefreshTeams()

	return true
end

function AdminNeo.RemoveGroupFromTeams(groupName)
	local changed = false

	for _, team in ipairs(AdminNeo.Teams) do
		local kept = {}

		for _, name in ipairs(team.groups or {}) do
			if name ~= groupName then
				kept[#kept + 1] = name
			else
				changed = true
			end
		end

		team.groups = kept
	end

	if changed then
		AdminNeo.SaveTeams()
		AdminNeo.RefreshTeams()
	end

	return changed
end

function AdminNeo.GenerateDefaultTeams()
	local takenGroup = {}
	local takenName = {}

	for _, team in ipairs(AdminNeo.Teams) do
		takenName[string.lower(team.name)] = true

		for _, groupName in ipairs(team.groups or {}) do
			takenGroup[groupName] = true
		end
	end

	local created = 0

	for _, group in ipairs(AdminNeo.SortedGroups()) do
		if group.name ~= C.DefaultGroup and not takenGroup[group.name] then
			local base = string.Trim(group.title ~= "" and group.title or group.name)
			local name = AdminNeo.CleanText(base, 32)

			if name == "" then
				name = group.name
			end

			local candidate = name
			local counter = 2

			while takenName[string.lower(candidate)] do
				candidate = string.format("%s %d", string.sub(name, 1, 29), counter)
				counter = counter + 1
			end

			AdminNeo.Teams[#AdminNeo.Teams + 1] = {
				name = candidate,
				color = { group.color and group.color.r or 200, group.color and group.color.g or 200, group.color and group.color.b or 200 },
				order = #AdminNeo.Teams + 1,
				groups = { group.name },
				values = {},
			}

			takenName[string.lower(candidate)] = true
			takenGroup[group.name] = true
			created = created + 1
		end
	end

	if created > 0 then
		AdminNeo.SaveTeams()
	end

	return created
end

function AdminNeo.LoadTeams()
	AdminNeo.Teams = {}

	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.teams)
	if not istable(data) then
		local created = AdminNeo.GenerateDefaultTeams()
		AdminNeo.BuildTeamIndex()
		return created
	end

	for _, entry in ipairs(data) do
		if istable(entry) then
			local name = AdminNeo.CleanText(entry.name or "", 32)

			if name ~= "" and not AdminNeo.GetTeamByName(name) then
				AdminNeo.Teams[#AdminNeo.Teams + 1] = {
					name = name,
					color = toColor(entry.color),
					order = #AdminNeo.Teams + 1,
					groups = AdminNeo.SanitizeTeamGroups(entry.groups),
					values = AdminNeo.SanitizeTeamValues(entry.values),
				}
			end
		end
	end

	if #AdminNeo.Teams == 0 then
		AdminNeo.GenerateDefaultTeams()
	end

	AdminNeo.BuildTeamIndex()
	return #AdminNeo.Teams
end

function AdminNeo.SaveTeams()
	local out = {}

	for _, team in ipairs(AdminNeo.Teams) do
		out[#out + 1] = {
			name = team.name,
			color = { team.color[1], team.color[2], team.color[3] },
			groups = team.groups or {},
			values = team.values or {},
		}
	end

	AdminNeo.SaveJsonFile(AdminNeo.Storage.teams, out)
end

local APPLY_ORDER = {
	"maxHealth",
	"health",
	"armor",
	"gravity",
	"jumpPower",
	"runSpeed",
	"walkSpeed",
	"duckSpeed",
	"unDuckSpeed",
	"stepSize",
}

local function applyKey(ply, key, value)
	if key == "maxHealth" then
		pcall(function() ply:SetMaxHealth(value) end)
	elseif key == "health" then
		local maxHealth = ply:GetMaxHealth()
		pcall(function() ply:SetHealth(math.min(value, maxHealth)) end)
	elseif key == "armor" then
		pcall(function() ply:SetArmor(value) end)
	elseif key == "gravity" then
		pcall(function() ply:SetGravity(value) end)
	elseif key == "jumpPower" then
		pcall(function() ply:SetJumpPower(value) end)
	elseif key == "runSpeed" then
		pcall(function() ply:SetRunSpeed(value) end)
	elseif key == "walkSpeed" then
		pcall(function() ply:SetWalkSpeed(value) end)
	elseif key == "duckSpeed" then
		pcall(function() ply:SetDuckSpeed(value) end)
	elseif key == "unDuckSpeed" then
		pcall(function() ply:SetUnDuckSpeed(value) end)
	elseif key == "stepSize" then
		pcall(function() ply:SetStepSize(value) end)
	end
end

function AdminNeo.ResetTeamValues(ply, values)
	if not IsValid(ply) or not istable(values) then return end

	for _, key in ipairs(APPLY_ORDER) do
		local def = AdminNeo.TeamDefaults[key]

		if values[key] ~= nil and def then
			applyKey(ply, key, def[1])
		end
	end
end

function AdminNeo.ApplyTeam(ply, force)
	if not IsValid(ply) then return end

	local team = AdminNeo.GetPlayerTeam(ply)
	local oldTeam = ply.AdminNeo_Team
	local oldValues = ply.AdminNeo_TeamValues

	if not force and oldTeam and team and oldTeam.name == team.name and ply:Team() == team.index then
		return
	end

	if oldValues then
		AdminNeo.ResetTeamValues(ply, oldValues)
		ply.AdminNeo_TeamValues = nil
	end

	if team then
		ply.AdminNeo_Team = team
		ply.AdminNeo_TeamValues = table.Copy(team.values)

		if not TEAM.GetName(team.index) or TEAM.GetName(team.index) == "" then
			TEAM.SetUp(team.index, team.name, Color(team.color[1], team.color[2], team.color[3]))
		end

		if ply:Team() ~= team.index then
			pcall(function() ply:SetTeam(team.index) end)
		end

		if ply.AdminNeo_TeamSync ~= AdminNeo.TeamSyncVersion and AdminNeo.SyncTeamsTo then
			AdminNeo.SyncTeamsTo(ply)
		end

		if ply:Alive() then
			for _, key in ipairs(APPLY_ORDER) do
				if team.values[key] ~= nil then
					applyKey(ply, key, team.values[key])
				end
			end

			local model = team.values.model
			if model and model ~= "" then
				pcall(function()
					local path = player_manager.TranslatePlayerModel(model)
					if path and util.IsValidModel(path) then
						ply:SetModel(path)
					end
				end)
			end
		end
	else
		ply.AdminNeo_Team = nil

		local current = ply:Team()
		if AdminNeo.TeamOwnIndexes and AdminNeo.TeamOwnIndexes[current] then
			pcall(function() ply:SetTeam(0) end)
		end
	end
end

function AdminNeo.SyncTeamsTo(ply)
	if not IsValid(ply) then return end

	local count = math.min(#AdminNeo.Teams, 64)

	net.Start("AdminNeo_Teams")
		net.WriteUInt(count, 8)

		for i = 1, count do
			local entry = AdminNeo.Teams[i]

			net.WriteUInt(math.max(entry.index or 0, 0), 16)
			net.WriteString(string.sub(entry.name or "", 1, 32))
			net.WriteUInt(math.Clamp(entry.color[1], 0, 255), 8)
			net.WriteUInt(math.Clamp(entry.color[2], 0, 255), 8)
			net.WriteUInt(math.Clamp(entry.color[3], 0, 255), 8)
		end
	net.Send(ply)

	ply.AdminNeo_TeamSync = AdminNeo.TeamSyncVersion
end

function AdminNeo.SyncTeamsToAll()
	for _, ply in ipairs(player.GetAll()) do
		AdminNeo.SyncTeamsTo(ply)
	end
end

function AdminNeo.RefreshTeams()
	AdminNeo.BuildTeamIndex()

	AdminNeo.TeamSyncVersion = (AdminNeo.TeamSyncVersion or 0) + 1

	for _, entry in ipairs(AdminNeo.Teams) do
		if entry.index then
			TEAM.SetUp(entry.index, entry.name, Color(entry.color[1], entry.color[2], entry.color[3]))
		end
	end

	for _, ply in ipairs(player.GetAll()) do
		AdminNeo.ApplyTeam(ply, true)
	end

	AdminNeo.SyncTeamsToAll()
end

local function buildTeamPayload(team)
	return {
		name = team.name,
		index = team.index or 0,
		color = { team.color[1], team.color[2], team.color[3] },
		groups = team.groups or {},
		values = team.values or {},
	}
end

function AdminNeo.TeamListForMenu()
	local list = {}

	for _, team in ipairs(AdminNeo.Teams) do
		list[#list + 1] = buildTeamPayload(team)
	end

	return list
end

net.Receive("AdminNeo_TeamEdit", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.HasPermission(ply, "teams") then
		return fail(ply, "Недостаточно прав для работы с командами.")
	end

	local raw = net.ReadString()
	if #raw > 9000 then return end

	local payload = util.JSONToTable(raw or "")
	if not istable(payload) then return end

	local action = tostring(payload.action or "update")

	if action == "create" then
		local name = AdminNeo.CleanText(payload.name or "", 32)

		if #name < 2 then
			return fail(ply, "Название команды: минимум 2 символа.")
		end
		if AdminNeo.GetTeamByName(name) then
			return fail(ply, "Команда с таким названием уже есть.")
		end
		if #AdminNeo.Teams >= C.TeamMaxCount then
			return fail(ply, "Достигнут лимит команд: " .. C.TeamMaxCount .. ".")
		end

		local team = {
			name = name,
			color = toColor(payload.color),
			order = #AdminNeo.Teams + 1,
			groups = {},
			values = AdminNeo.SanitizeTeamValues(payload.values),
		}

		AdminNeo.AssignTeamGroups(team, AdminNeo.SanitizeTeamGroups(payload.groups))
		AdminNeo.Teams[#AdminNeo.Teams + 1] = team

		AdminNeo.SaveTeams()
		AdminNeo.RefreshTeams()
		AdminNeo.Log("создание команды", ply, nil, name)

		done(ply, "Команда " .. name .. " создана.")
		AdminNeo.SendMenuData(ply)
		return
	end

	if action == "delete" then
		local name = tostring(payload.name or "")

		for index, team in ipairs(AdminNeo.Teams) do
			if team.name == name then
				table.remove(AdminNeo.Teams, index)

				AdminNeo.SaveTeams()
				AdminNeo.RefreshTeams()
				AdminNeo.Log("удаление команды", ply, nil, name)

				done(ply, "Команда " .. name .. " удалена.")
				AdminNeo.SendMenuData(ply)
				return
			end
		end

		return fail(ply, "Команда не найдена.")
	end

	local team = AdminNeo.GetTeamByName(tostring(payload.name or ""))
	if not team then
		return fail(ply, "Команда не найдена.")
	end

	local newName = AdminNeo.CleanText(payload.newName or team.name, 32)
	if #newName < 2 then
		newName = team.name
	end

	if newName ~= team.name then
		local existing = AdminNeo.GetTeamByName(newName)

		if existing and existing ~= team then
			return fail(ply, "Такое название команды уже занято.")
		end

		team.name = newName
	end

	team.color = toColor(payload.color)
	team.values = AdminNeo.SanitizeTeamValues(payload.values)
	AdminNeo.AssignTeamGroups(team, AdminNeo.SanitizeTeamGroups(payload.groups))

	AdminNeo.SaveTeams()
	AdminNeo.RefreshTeams()
	AdminNeo.Log("изменение команды", ply, nil, team.name)

	done(ply, "Команда " .. team.name .. " сохранена.")
	AdminNeo.SendMenuData(ply)
end)

AdminNeo.RegisterCommand({
	name = "teams",
	permission = "teams",
	usage = "[default]",
	desc = "Список команд сервера и их групп",
	fn = function(ply, args)
		local action = string.lower(string.Trim(args or ""))

		if action == "default" or action == "autogen" then
			local created = AdminNeo.GenerateDefaultTeams()

			AdminNeo.RefreshTeams()

			if created == 0 then
				return done(ply, "Все группы уже распределены по командам.")
			end

			AdminNeo.Log("команды по группам", ply, nil, "создано: " .. created)
			return done(ply, string.format("Создано команд: %d. Всего: %d.", created, #AdminNeo.Teams))
		end

		if #AdminNeo.Teams == 0 then
			return done(ply, "Команды не настроены. Создать по группам: !teams default")
		end

		local lines = {}

		for _, team in ipairs(AdminNeo.Teams) do
			local groups = #(team.groups or {}) > 0 and table.concat(team.groups, ", ") or "нет групп"
			lines[#lines + 1] = string.format("%s [%d] — %s", team.name, team.index or 0, groups)
		end

		AdminNeo.Notify(ply, "Команды (" .. #AdminNeo.Teams .. "):\n" .. table.concat(lines, "\n"), C.AccentColor, true)
	end,
})

hook.Add("PlayerSpawn", "AdminNeo_TeamSpawn", function(ply)
	AdminNeo.ApplyTeam(ply, true)
end)

hook.Add("PlayerInitialSpawn", "AdminNeo_TeamInitialSpawn", function(ply)
	timer.Simple(0, function()
		if IsValid(ply) then
			AdminNeo.ApplyTeam(ply, true)
		end
	end)
end)

-- --------------------------------------------------------------------
--  sv_loadout.lua — лоадауты по группам
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.Loadouts = AdminNeo.Loadouts or {}

local C = AdminNeo.Config
local MAX_WEAPONS = 16

AdminNeo.LoadoutReplace = true

function AdminNeo.LoadLoadoutSettings()
	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.loadoutcfg)

	AdminNeo.LoadoutReplace = not (istable(data) and data.replace == false)

	return AdminNeo.LoadoutReplace
end

function AdminNeo.SaveLoadoutSettings()
	AdminNeo.SaveJsonFile(AdminNeo.Storage.loadoutcfg, {
		replace = AdminNeo.LoadoutReplace ~= false,
	})
end

util.AddNetworkString("AdminNeo_LoadoutSave")
util.AddNetworkString("AdminNeo_LoadoutTest")
util.AddNetworkString("AdminNeo_LoadoutSettings")

AdminNeo.AccessRegistry = AdminNeo.AccessRegistry or {}
AdminNeo.AccessRegistry.loadout = AdminNeo.AccessRegistry.loadout or {
	group = "superadmin",
	desc = "URS Loadout: оружие группы при спавне",
	category = "Сервер",
}

local function knownWeapon(class)
	class = tostring(class or "")
	if class == "" then return nil end
	if not weapons or not isfunction(weapons.GetStored) then return nil end
	if istable(weapons.GetStored(class)) then return class end
	return nil
end

function AdminNeo.IsKnownWeapon(class)
	return knownWeapon(class) ~= nil
end

local function reply(ply, text, ok)
	AdminNeo.Notify(ply, tostring(text or ""), ok and C.SuccessColor or C.ErrorColor)
end

local function cleanStoredLoadout(list)
	local out = {}
	local seen = {}

	if not istable(list) then return out end

	for _, class in ipairs(list) do
		class = tostring(class or "")

		if class ~= "" and not seen[class] then
			seen[class] = true
			out[#out + 1] = class

			if #out >= MAX_WEAPONS then break end
		end
	end

	return out
end

function AdminNeo.SanitizeLoadout(list)
	local out = {}
	local seen = {}

	if not istable(list) then return out end

	for _, class in ipairs(list) do
		class = tostring(class or "")

		if class ~= "" and not seen[class] and knownWeapon(class) then
			seen[class] = true
			out[#out + 1] = class

			if #out >= MAX_WEAPONS then break end
		end
	end

	return out
end

function AdminNeo.LoadLoadouts()
	AdminNeo.Loadouts = {}

	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.loadouts)
	if not istable(data) then return 0 end

	local count = 0

	for group, entry in pairs(data) do
		group = string.lower(tostring(group))

		if AdminNeo.Groups[group] then
			local source = entry

			if istable(entry) and not entry[1] and istable(entry.weapons) then
				source = entry.weapons
			end

			local clean = cleanStoredLoadout(source)

			if #clean > 0 then
				AdminNeo.Loadouts[group] = clean
				count = count + 1
			end
		end
	end

	return count
end

function AdminNeo.SaveLoadouts()
	local out = {}

	for group, list in pairs(AdminNeo.Loadouts) do
		if istable(list) and #list > 0 then
			out[group] = list
		end
	end

	AdminNeo.SaveJsonFile(AdminNeo.Storage.loadouts, out)
end

function AdminNeo.GetLoadout(groupName)
	local list = AdminNeo.Loadouts[tostring(groupName or "")]
	if not istable(list) then return {} end

	local out = {}

	for index, class in ipairs(list) do
		out[index] = class
	end

	return out
end

function AdminNeo.SetLoadout(groupName, list)
	groupName = string.lower(tostring(groupName or ""))

	if not AdminNeo.Groups[groupName] then
		return false, "группа не найдена: " .. groupName
	end

	local clean = AdminNeo.SanitizeLoadout(list)

	if #clean == 0 then
		AdminNeo.Loadouts[groupName] = nil
	else
		AdminNeo.Loadouts[groupName] = clean
	end

	AdminNeo.SaveLoadouts()

	return true, #clean
end

local ALWAYS_KEEP = {
	gmod_hands = true,
	weapon_hands = true,
	keys = true,
}

local function stripExtraWeapons(ply, list)
	local keep = {}

	for _, class in ipairs(list) do
		keep[class] = true
	end

	for _, weapon in ipairs(ply:GetWeapons()) do
		local class = weapon:GetClass()

		if not keep[class] and not ALWAYS_KEEP[class] then
			ply:StripWeapon(class)
		end
	end
end

function AdminNeo.ApplyLoadout(ply, replace, selectPrimary)
	if not IsValid(ply) or not ply:Alive() then return 0 end

	local groupName = AdminNeo.GetGroupName(ply)
	local list = AdminNeo.Loadouts[groupName]
	if not istable(list) or #list == 0 then return 0 end

	if replace ~= false then
		stripExtraWeapons(ply, list)
	end

	local given = 0

	for _, class in ipairs(list) do
		if knownWeapon(class) then
			if not ply:HasWeapon(class) then
				ply:Give(class)
				given = given + 1
			end
		end
	end

	if selectPrimary ~= false and list[1] and ply:HasWeapon(list[1]) then
		ply:SelectWeapon(list[1])
	end

	return given
end

hook.Add("PlayerLoadout", "AdminNeo_URSLoadout", function(ply)
	AdminNeo.ApplyLoadout(ply, AdminNeo.LoadoutReplace ~= false, true)
end)

hook.Add("PlayerSpawn", "AdminNeo_URSLoadout", function(ply)
	timer.Simple(0.25, function()
		if IsValid(ply) and ply:Alive() then
			AdminNeo.ApplyLoadout(ply, AdminNeo.LoadoutReplace ~= false, true)
		end
	end)
end)

local function parseWords(text)
	local words = {}

	for token in string.gmatch(tostring(text or ""), "%S+") do
		words[#words + 1] = token
	end

	return words
end

local function describeLoadout(ply, groupName)
	local list = AdminNeo.GetLoadout(groupName)

	if #list == 0 then
		reply(ply, string.format("URS Loadout группы %s пуст.", groupName), true)
		return
	end

	reply(ply, string.format("URS Loadout %s: %s", groupName, table.concat(list, " ")), true)
end

AdminNeo.RegisterCommand({
	name = "loadout",
	aliases = { "ursloadout" },
	permission = "loadout",
	category = "Сервер",
	usage = "add <группа> <оружие...> | remove <группа> <оружие...|*> | clear <группа> | list <группа>",
	desc = "URS Loadout: оружие, с которым группа спавнится",
	fn = function(ply, argsString)
		local words = parseWords(argsString)
		local action = string.lower(words[1] or "")
		local groupName = string.lower(words[2] or "")

		if action == "" or groupName == "" then
			reply(ply, "Использование: loadout add|remove|clear|list <группа> [оружие...]", false)
			return
		end

		if not AdminNeo.Groups[groupName] then
			reply(ply, "Группа не найдена: " .. groupName, false)
			return
		end

		if action == "list" then
			describeLoadout(ply, groupName)
			return
		end

		local list = AdminNeo.GetLoadout(groupName)

		if action == "add" then
			for index = 3, #words do
				local class = words[index]

				if not AdminNeo.IsKnownWeapon(class) then
					reply(ply, "Неизвестный класс оружия: " .. class, false)
				elseif not table.HasValue(list, class) then
					list[#list + 1] = class
				end
			end
		elseif action == "remove" then
			if words[3] == "*" then
				list = {}
			else
				local drop = {}

				for index = 3, #words do
					drop[words[index]] = true
				end

				local kept = {}

				for _, class in ipairs(list) do
					if not drop[class] then
						kept[#kept + 1] = class
					end
				end

				list = kept
			end
		elseif action == "clear" then
			list = {}
		else
			reply(ply, "Неизвестное действие: " .. action, false)
			return
		end

		local ok, count = AdminNeo.SetLoadout(groupName, list)

		if not ok then
			reply(ply, tostring(count), false)
			return
		end

		AdminNeo.Log("URS Loadout", ply, nil, string.format("%s | %d ед.", groupName, count))

		if IsValid(ply) then
			AdminNeo.SendMenuData(ply)
		end

		describeLoadout(ply, groupName)
	end,
})

net.Receive("AdminNeo_LoadoutSave", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "loadoutsave", 1) then return end

	if not AdminNeo.HasPermission(ply, "loadout") then
		return AdminNeo.Notify(ply, "Недостаточно прав: loadout", C.ErrorColor)
	end

	local raw = net.ReadString()
	if #raw > 4000 then return end

	local payload = util.JSONToTable(raw or "")
	if not istable(payload) then return end

	local groupName = tostring(payload.group or "")
	if not AdminNeo.Groups[groupName] then return end

	local ok, count = AdminNeo.SetLoadout(groupName, payload.weapons)

	if not ok then
		return AdminNeo.Notify(ply, tostring(count), C.ErrorColor)
	end

	AdminNeo.Log("URS Loadout", ply, nil, string.format("%s | %d ед.", groupName, count))
	AdminNeo.Notify(ply, string.format("URS Loadout группы %s сохранён: %d ед.", groupName, count), C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

net.Receive("AdminNeo_LoadoutTest", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.HasPermission(ply, "loadout") then
		return AdminNeo.Notify(ply, "Недостаточно прав: loadout", C.ErrorColor)
	end

	local groupName = string.lower(tostring(net.ReadString() or ""))
	local list = AdminNeo.GetLoadout(groupName)

	if #list == 0 then
		return AdminNeo.Notify(ply, string.format("URS Loadout группы %s пуст.", groupName), C.ErrorColor)
	end

	local given = 0

	for _, class in ipairs(list) do
		if knownWeapon(class) and not ply:HasWeapon(class) then
			ply:Give(class)
			given = given + 1
		end
	end

	if list[1] and ply:HasWeapon(list[1]) then
		ply:SelectWeapon(list[1])
	end

	AdminNeo.Notify(ply, string.format("Выдано %d ед. из лоадаута %s.", given, groupName), C.SuccessColor)
end)

net.Receive("AdminNeo_LoadoutSettings", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "loadoutcfg", 1) then return end

	if not AdminNeo.HasPermission(ply, "loadout") then
		return AdminNeo.Notify(ply, "Недостаточно прав: loadout", C.ErrorColor)
	end

	local value = net.ReadBit() == 1

	AdminNeo.LoadoutReplace = value
	AdminNeo.SaveLoadoutSettings()
	AdminNeo.Log("URS Loadout", ply, nil, value and "замена оружия включена" or "замена оружия выключена")
	AdminNeo.Notify(ply, value and "При спавне оружие будет заменяться лоадаутом." or "При спавне лоадаут будет только дополнять оружие.", C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)
util.AddNetworkString("AdminNeo_LoadoutApply")

net.Receive("AdminNeo_LoadoutApply", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "loadoutapply", 1) then return end
	if not AdminNeo.HasPermission(ply, "loadout") then return end

	local list = util.JSONToTable(net.ReadString() or "")

	if not istable(list) then return end

	local applied = ply.AdminNeo_LiveLoadout or {}

	for _, class in ipairs(applied) do
		if not table.HasValue(list, class) and ply:HasWeapon(class) then
			pcall(function() ply:StripWeapon(class) end)
		end
	end

	for _, class in ipairs(list) do
		if type(class) == "string" and class ~= "" and not ply:HasWeapon(class) then
			pcall(function() ply:Give(class) end)
		end
	end

	ply.AdminNeo_LiveLoadout = list
end)
hook.Add("PlayerLoadout", "AdminNeo_LoadoutOverride", function(ply)
	if not IsValid(ply) then return end
	if not AdminNeo.LoadoutReplace then return end

	local group = AdminNeo.GetGroupName and AdminNeo.GetGroupName(ply)
	local list = group and AdminNeo.Loadouts and AdminNeo.Loadouts[group]

	if not istable(list) or #list == 0 then return end

	ply:StripWeapons()

	for _, class in ipairs(list) do
		if type(class) == "string" and class ~= "" then
			pcall(function() ply:Give(class) end)
		end
	end

	return false
end)

-- --------------------------------------------------------------------
--  sv_motd.lua — MOTD
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_Motd")
util.AddNetworkString("AdminNeo_MotdSave")
util.AddNetworkString("AdminNeo_MotdBuild")

local CONTENT_FILE = AdminNeo.Storage.motd
local SETTINGS_FILE = AdminNeo.Storage.motdConfig

AdminNeo.MotdSettings = {
	onJoin = C.MotdOnJoin ~= false,
	delay = tonumber(C.MotdDelay) or 2,
}

local function isUrl(content)
	content = tostring(content or "")

	return #content <= 512 and not string.find(content, "%s") and string.match(content, "^https?://") ~= nil
end

AdminNeo.IsMotdUrl = isUrl

local function escapeHtml(text)
	text = tostring(text or "")
	text = string.gsub(text, "&", "&amp;")
	text = string.gsub(text, "<", "&lt;")
	text = string.gsub(text, ">", "&gt;")

	return text
end

AdminNeo.EscapeHtml = escapeHtml

local function serverHostname()
	local convar = GetConVar("hostname")
	local name = convar and convar:GetString() or ""

	if name == "" then
		name = "Garry's Mod"
	end

	return name
end

function AdminNeo.MotdStaffList()
	local list = {}

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and AdminNeo.IsStaff(ply) then
			local group = AdminNeo.GetGroup(ply)

			list[#list + 1] = {
				name = ply:Nick(),
				group = group and group.title or "",
				level = group and group.level or 0,
			}
		end
	end

	table.sort(list, function(a, b)
		if a.level == b.level then return a.name < b.name end
		return a.level > b.level
	end)

	return list
end

function AdminNeo.MotdAddonList()
	local list = {}
	local ok, addons = pcall(engine.GetAddons)

	if ok and istable(addons) then
		for _, addon in pairs(addons) do
			if istable(addon) and addon.title and addon.title ~= "" then
				list[#list + 1] = AdminNeo.CleanText(addon.title, 64)
			end
		end
	end

	table.sort(list)

	return list
end

function AdminNeo.DefaultMotdConfig()
	return {
		title = "",
		welcome = "Добро пожаловать на сервер",
		rules = "Уважайте других игроков и администрацию.\nНе используйте читы, баги и стороннее ПО.\nНе спамьте в чате и не мешайте игре.\nСлушайте указания администрации.",
		showStaff = false,
		showAddons = false,
		showInfo = true,
	}
end

function AdminNeo.MotdConfig()
	local config = AdminNeo.MotdSettings.builder

	if not istable(config) then
		return AdminNeo.DefaultMotdConfig()
	end

	local defaults = AdminNeo.DefaultMotdConfig()

	return {
		title = tostring(config.title or defaults.title),
		welcome = tostring(config.welcome or defaults.welcome),
		rules = tostring(config.rules or defaults.rules),
		showStaff = config.showStaff and true or false,
		showAddons = config.showAddons and true or false,
		showInfo = config.showInfo ~= false,
	}
end

function AdminNeo.BuildMotdHtml(config)
	config = istable(config) and config or AdminNeo.MotdConfig()

	local hostname = serverHostname()
	local title = string.Trim(tostring(config.title or ""))

	if title == "" then
		title = hostname
	end

	local parts = {
		'<!DOCTYPE html><html lang="ru"><head><meta charset="utf-8">',
		'<style>',
		'*{box-sizing:border-box}',
		'body{margin:0;padding:32px;background:#14161c;color:#e8edf4;font-family:Arial,Helvetica,sans-serif}',
		'h1{margin:0 0 6px;font-size:30px;color:#54b6ff}',
		'sub{display:block;margin-bottom:24px;color:#929bac;font-size:14px;letter-spacing:1px;text-transform:uppercase}',
		'.card{max-width:820px;background:#1f232c;border:1px solid #323a49;border-radius:12px;padding:24px;margin-bottom:18px}',
		'.row{display:flex;justify-content:space-between;padding:8px 0;border-bottom:1px solid #2a303c;font-size:15px}',
		'.row span{color:#929bac}',
		'h2{margin:0 0 12px;font-size:18px;color:#ffc846}',
		'ul{margin:0;padding-left:20px;line-height:1.7}',
		'table{width:100%;border-collapse:collapse;font-size:14px}',
		'th,td{text-align:left;padding:7px 4px;border-bottom:1px solid #2a303c}',
		'th{color:#929bac;font-weight:normal}',
		'.tag{display:inline-block;padding:1px 8px;border-radius:10px;background:#273041;color:#9fb0c6;font-size:12px}',
		'.hint{margin-top:22px;padding:12px 14px;border-radius:8px;background:#20293a;color:#9fb0c6;font-size:13px}',
		'code{color:#ffc846}',
		'</style></head><body>',
		'<h1>', escapeHtml(title), '</h1>',
	}

	local welcome = string.Trim(tostring(config.welcome or ""))

	if welcome ~= "" then
		parts[#parts + 1] = '<sub>' .. escapeHtml(welcome) .. '</sub>'
	end

	if config.showInfo ~= false then
		parts[#parts + 1] = '<div class="card">'
		parts[#parts + 1] = string.format('<div class="row"><span>Карта</span><b>%s</b></div>', escapeHtml(game.GetMap()))
		parts[#parts + 1] = string.format('<div class="row"><span>Игроков</span><b>%d / %d</b></div>', #player.GetAll(), game.MaxPlayers())
		parts[#parts + 1] = string.format('<div class="row"><span>Аддон</span><b>AdminNeo v%s</b></div>', escapeHtml(AdminNeo.Version or "?"))
		parts[#parts + 1] = string.format('<div class="row"><span>Дата</span><b>%s</b></div>', os.date("%d.%m.%Y"))
		parts[#parts + 1] = '</div>'
	end

	local rules = {}

	for line in string.gmatch(tostring(config.rules or ""), "[^\r\n]+") do
		line = string.Trim(line)

		if line ~= "" then
			rules[#rules + 1] = "<li>" .. escapeHtml(line) .. "</li>"
		end
	end

	if #rules > 0 then
		parts[#parts + 1] = '<div class="card"><h2>Правила</h2><ul>' .. table.concat(rules) .. '</ul></div>'
	end

	if config.showStaff then
		local staff = AdminNeo.MotdStaffList()

		parts[#parts + 1] = '<div class="card"><h2>Персонал</h2>'

		if #staff == 0 then
			parts[#parts + 1] = '<div class="hint">Сейчас никого из администрации нет в игре.</div>'
		else
			parts[#parts + 1] = '<table><tr><th>Игрок</th><th>Должность</th></tr>'

			for _, entry in ipairs(staff) do
				parts[#parts + 1] = string.format('<tr><td>%s</td><td><span class="tag">%s</span></td></tr>',
					escapeHtml(entry.name), escapeHtml(entry.group))
			end

			parts[#parts + 1] = '</table>'
		end

		parts[#parts + 1] = '</div>'
	end

	if config.showAddons then
		local addons = AdminNeo.MotdAddonList()

		parts[#parts + 1] = '<div class="card"><h2>Аддоны сервера</h2>'

		if #addons == 0 then
			parts[#parts + 1] = '<div class="hint">Список аддонов недоступен.</div>'
		else
			parts[#parts + 1] = '<ul>'

			for index, name in ipairs(addons) do
				if index > 80 then break end
				parts[#parts + 1] = '<li>' .. escapeHtml(name) .. '</li>'
			end

			parts[#parts + 1] = '</ul>'
		end

		parts[#parts + 1] = '</div>'
	end

	parts[#parts + 1] = '<div class="hint">MOTD настраивается в меню AdminNeo → MOTD, команда <code>!motd</code>.</div>'
	parts[#parts + 1] = '</body></html>'

	return table.concat(parts)
end

function AdminNeo.BuiltinMotd()
	return AdminNeo.BuildMotdHtml(AdminNeo.DefaultMotdConfig())
end

function AdminNeo.MotdContent()
	local raw = file.Read(CONTENT_FILE, "DATA")

	if raw == nil then return nil end

	raw = string.Trim(raw)

	if raw == "" then return nil end

	if #raw > 65535 then
		raw = string.sub(raw, 1, 65535)
	end

	return raw
end

function AdminNeo.SetMotdContent(content)
	content = tostring(content or "")

	if #content > 65535 then
		return false, "текст MOTD слишком длинный (максимум 64 КБ)"
	end

	if content ~= "" and not isUrl(content) and not string.find(content, "<") then
		return false, "нужен URL (http/https) или HTML-код страницы"
	end

	file.CreateDir("adminneo")
	file.Write(CONTENT_FILE, content)

	return true
end

function AdminNeo.LoadMotd()
	local settings = AdminNeo.DecodeJsonFile(SETTINGS_FILE)

	if istable(settings) then
		AdminNeo.MotdSettings.onJoin = settings.onJoin ~= false
		AdminNeo.MotdSettings.delay = math.Clamp(tonumber(settings.delay) or 2, 0, 60)

		if isUrl(settings.url) and AdminNeo.MotdContent() == nil then
			AdminNeo.SetMotdContent(settings.url)
		end

		if istable(settings.builder) then
			AdminNeo.MotdSettings.builder = settings.builder
		end
	else
		local legacy = string.Trim(file.Read(CONTENT_FILE, "DATA") or "")

		if isUrl(legacy) then
			AdminNeo.SetMotdContent(legacy)
		end
	end

	AdminNeo.MotdSettings.builder = AdminNeo.MotdConfig()

	if AdminNeo.MotdContent() == nil then
		AdminNeo.SetMotdContent(AdminNeo.BuiltinMotd())
		MsgN("[AdminNeo] MOTD: создан data/" .. CONTENT_FILE .. " (встроенная страница)")
	end

	AdminNeo.SaveMotdSettings()
end

function AdminNeo.SaveMotdSettings()
	AdminNeo.SaveJsonFile(SETTINGS_FILE, {
		onJoin = AdminNeo.MotdSettings.onJoin,
		delay = AdminNeo.MotdSettings.delay,
		builder = AdminNeo.MotdConfig(),
	})
end

function AdminNeo.ShowMotd(ply)
	if not IsValid(ply) then return false end

	local content = AdminNeo.MotdContent() or AdminNeo.BuiltinMotd()

	net.Start("AdminNeo_Motd")

	if isUrl(content) then
		net.WriteUInt(0, 2)
		net.WriteString(content)
	else
		net.WriteUInt(1, 2)
		net.WriteString(content)
	end

	net.Send(ply)

	return true
end

function AdminNeo.MotdForMenu()
	local content = AdminNeo.MotdContent()
	local payload = {
		onJoin = AdminNeo.MotdSettings.onJoin,
		delay = AdminNeo.MotdSettings.delay,
		url = "",
		builtin = content == nil,
		html = false,
		builder = AdminNeo.MotdConfig(),
		staffCount = #AdminNeo.MotdStaffList(),
		addonCount = #AdminNeo.MotdAddonList(),
	}

	if isUrl(content) then
		payload.url = content
	elseif content ~= nil then
		payload.html = true
	end

	return payload
end

local function describe()
	local content = AdminNeo.MotdContent()
	local source = "встроенная страница"

	if content ~= nil then
		source = isUrl(content) and content or "HTML из data/" .. CONTENT_FILE
	end

	return string.format("MOTD: %s | при входе: %s | задержка: %d с",
		source,
		AdminNeo.MotdSettings.onJoin and "да" or "нет",
		AdminNeo.MotdSettings.delay)
end

AdminNeo.RegisterCommand({
	name = "motd",
	usage = "[url | html | on | off | delay N | clear]",
	desc = "Показать MOTD или задать страницу",
	fn = function(ply, args)
		local text = string.Trim(args or "")

		if text == "" then
			if not IsValid(ply) then
				MsgN("[AdminNeo] " .. describe())
				return
			end

			AdminNeo.ShowMotd(ply)
			return
		end

		if IsValid(ply) and not AdminNeo.CanUse(ply, "motd", 90) then
			AdminNeo.Notify(ply, "Недостаточно прав для настройки MOTD.", C.ErrorColor)
			return
		end

		local first, rest = string.match(text, "^(%S*)%s*(.*)$")
		first = string.lower(first or "")

		if first == "on" or first == "off" then
			AdminNeo.MotdSettings.onJoin = first == "on"
			AdminNeo.SaveMotdSettings()
		elseif first == "delay" then
			AdminNeo.MotdSettings.delay = math.Clamp(tonumber(rest) or 2, 0, 60)
			AdminNeo.SaveMotdSettings()
		elseif first == "clear" then
			local ok, reason = AdminNeo.SetMotdContent(AdminNeo.BuiltinMotd())

			if not ok then
				AdminNeo.Notify(ply, tostring(reason), C.ErrorColor)
				return
			end
		else
			local ok, reason = AdminNeo.SetMotdContent(text)

			if not ok then
				AdminNeo.Notify(ply, tostring(reason), C.ErrorColor)
				return
			end
		end

		AdminNeo.Log("MOTD", ply, nil, describe())

		if IsValid(ply) then
			AdminNeo.Notify(ply, describe(), C.SuccessColor)
		end

		if AdminNeo.SendMenuData then
			AdminNeo.SendMenuData(ply)
		end
	end,
})

net.Receive("AdminNeo_MotdSave", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.CanUse(ply, "motd", 90) then
		AdminNeo.Notify(ply, "Недостаточно прав для настройки MOTD.", C.ErrorColor)
		return
	end

	local payload = util.JSONToTable(net.ReadString() or "")
	if not istable(payload) then return end

	AdminNeo.MotdSettings.onJoin = payload.onJoin and true or false
	AdminNeo.MotdSettings.delay = math.Clamp(tonumber(payload.delay) or 2, 0, 60)
	AdminNeo.SaveMotdSettings()

	local url = AdminNeo.CleanText(payload.url or "", 512)

	if url ~= "" then
		local ok, reason = AdminNeo.SetMotdContent(url)

		if not ok then
			AdminNeo.Notify(ply, tostring(reason), C.ErrorColor)
			return
		end
	elseif payload.clear and AdminNeo.MotdContent() ~= nil and AdminNeo.IsMotdUrl(AdminNeo.MotdContent()) then
		AdminNeo.SetMotdContent(AdminNeo.BuiltinMotd())
	end

	AdminNeo.Log("MOTD", ply, nil, describe())
	AdminNeo.Notify(ply, describe(), C.SuccessColor)

	if AdminNeo.SendMenuData then
		AdminNeo.SendMenuData(ply)
	end
end)

hook.Add("PlayerInitialSpawn", "AdminNeo_MotdJoin", function(ply)
	if not AdminNeo.MotdSettings.onJoin then return end
	if AdminNeo.Pref and not AdminNeo.Pref(ply, "motdOnJoin", true) then return end

	local delay = math.Clamp(tonumber(AdminNeo.MotdSettings.delay) or 2, 0, 60)

	timer.Simple(delay, function()
		if IsValid(ply) then
			AdminNeo.ShowMotd(ply)
		end
	end)
end)

net.Receive("AdminNeo_MotdBuild", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.CanUse(ply, "motd", 90) then
		AdminNeo.Notify(ply, "Недостаточно прав для настройки MOTD.", C.ErrorColor)
		return
	end

	local payload = util.JSONToTable(net.ReadString() or "")
	if not istable(payload) then return end

	AdminNeo.MotdSettings.builder = {
		title = AdminNeo.CleanText(payload.title or "", 64),
		welcome = AdminNeo.CleanText(payload.welcome or "", 160),
		rules = string.sub(tostring(payload.rules or ""), 1, 2000),
		showStaff = payload.showStaff and true or false,
		showAddons = payload.showAddons and true or false,
		showInfo = payload.showInfo ~= false,
	}

	local ok, reason = AdminNeo.SetMotdContent(AdminNeo.BuildMotdHtml(AdminNeo.MotdConfig()))

	if not ok then
		AdminNeo.Notify(ply, tostring(reason), C.ErrorColor)
		return
	end

	AdminNeo.SaveMotdSettings()
	AdminNeo.Log("MOTD-конструктор", ply, nil, describe())
	AdminNeo.Notify(ply, "MOTD пересобран из выбранных разделов.", C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

-- --------------------------------------------------------------------
--  sv_backup.lua — резервные копии прав
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

local BACKUP_DIR = "adminneo/backups"
local BACKUP_KEEP = 15

AdminNeo.BackupDir = BACKUP_DIR

local function ensureDir()
	file.CreateDir(BACKUP_DIR)
end

local function readFile(path)
	return file.Read(path, "DATA") or ""
end

local function listBackups()
	ensureDir()

	local files = file.Find(BACKUP_DIR .. "/*.json", "DATA") or {}
	local list = {}

	for _, name in ipairs(files) do
		local stamp = tonumber(string.match(name, "^backup%-(%d+)%.json$") or "")

		if stamp then
			list[#list + 1] = { name = name, time = stamp }
		end
	end

	table.sort(list, function(a, b) return a.time > b.time end)

	return list
end

function AdminNeo.SnapshotRights(reason)
	ensureDir()

	local stamp = os.time()
	local payload = {
		time = stamp,
		reason = tostring(reason or ""),
		groups = readFile(AdminNeo.Storage.groups),
		access = readFile(AdminNeo.Storage.access),
		teams = readFile(AdminNeo.Storage.teams),
		loadouts = readFile(AdminNeo.Storage.loadouts),
		loadoutcfg = readFile(AdminNeo.Storage.loadoutcfg),
		adminbase = readFile(AdminNeo.Storage.adminbase),
		jailzone = readFile(AdminNeo.Storage.jailzone),
	}

	local name = string.format("%s/backup-%d.json", BACKUP_DIR, stamp)
	file.Write(name, util.TableToJSON(payload, true))

	local backups = listBackups()

	for index = BACKUP_KEEP + 1, #backups do
		file.Delete(BACKUP_DIR .. "/" .. backups[index].name)
	end

	return name
end

function AdminNeo.RestoreRights(name)
	local backups = listBackups()

	if #backups == 0 then
		return false, "резервных копий нет"
	end

	local target = nil

	if not name or name == "" or name == "latest" then
		target = backups[1]
	else
		local number = tonumber(name)

		if number then
			target = backups[number]
		else
			for _, entry in ipairs(backups) do
				if entry.name == name then
					target = entry
					break
				end
			end
		end
	end

	if not target then
		return false, "копия не найдена"
	end

	local raw = file.Read(BACKUP_DIR .. "/" .. target.name, "DATA")
	local payload = raw and util.JSONToTable(raw) or nil

	if not istable(payload) then
		return false, "файл копии повреждён"
	end

	file.CreateDir("adminneo")

	if istable(payload.groups) then
		payload.groups = util.TableToJSON(payload.groups, true)
	end

	if type(payload.groups) == "string" and payload.groups ~= "" then
		file.Write(AdminNeo.Storage.groups, payload.groups)
	end

	if type(payload.access) == "string" and payload.access ~= "" then
		file.Write(AdminNeo.Storage.access, payload.access)
	end

	if type(payload.teams) == "string" and payload.teams ~= "" then
		file.Write(AdminNeo.Storage.teams, payload.teams)
	end

	if type(payload.loadouts) == "string" and payload.loadouts ~= "" then
		file.Write(AdminNeo.Storage.loadouts, payload.loadouts)
	end

	if type(payload.loadoutcfg) == "string" and payload.loadoutcfg ~= "" then
		file.Write(AdminNeo.Storage.loadoutcfg, payload.loadoutcfg)
	end

	if type(payload.adminbase) == "string" and payload.adminbase ~= "" then
		file.Write(AdminNeo.Storage.adminbase, payload.adminbase)
	end

	if type(payload.jailzone) == "string" and payload.jailzone ~= "" then
		file.Write(AdminNeo.Storage.jailzone, payload.jailzone)
	end

	AdminNeo.BuildGroups()
	AdminNeo.LoadUserAccess()

	if AdminNeo.LoadLoadouts then
		AdminNeo.LoadLoadouts()
	end

	if AdminNeo.LoadLoadoutSettings then
		AdminNeo.LoadLoadoutSettings()
	end

	if AdminNeo.LoadAdminBase then
		AdminNeo.LoadAdminBase()
	end

	if AdminNeo.LoadJailZone then
		AdminNeo.LoadJailZone()
	end

	if AdminNeo.LoadTeams then
		AdminNeo.LoadTeams()
		AdminNeo.RefreshTeams()
	end

	for _, ply in ipairs(player.GetAll()) do
		if AdminNeo.SyncUsergroup then
			AdminNeo.SyncUsergroup(ply, true)
		end

		if AdminNeo.ApplyTeam then
			AdminNeo.ApplyTeam(ply, true)
		end
	end

	return true, target.name
end

local function describeBackups()
	local backups = listBackups()

	if #backups == 0 then
		return "Резервных копий нет. Сделать: !backup save"
	end

	local lines = { "Резервные копии (новые сверху):" }

	for index, entry in ipairs(backups) do
		if index > 8 then break end
		lines[#lines + 1] = string.format("%d) %s", index, os.date("%d.%m.%Y %H:%M:%S", entry.time))
	end

	lines[#lines + 1] = "Восстановить: !backup restore latest (или номер)"

	return table.concat(lines, "\n")
end

AdminNeo.RegisterCommand({
	name = "backup",
	permission = "groups",
	minLevel = 90,
	usage = "[save | restore <номер|latest>]",
	desc = "Резервная копия прав: группы, доступы, команды",
	fn = function(ply, args)
		local action, rest = string.match(string.Trim(args or ""), "^(%S*)%s*(.*)$")
		action = string.lower(action or "")

		if action == "" then
			AdminNeo.Notify(ply, describeBackups(), C.AccentColor, true)
			return
		end

		if action == "save" then
			local name = AdminNeo.SnapshotRights("вручную: " .. (IsValid(ply) and ply:Nick() or "консоль"))

			AdminNeo.Log("резервная копия", ply, nil, name)
			AdminNeo.Notify(ply, "Снимок прав сохранён: " .. name, C.SuccessColor)
			return
		end

		if action == "restore" then
			local okay, reason = AdminNeo.RestoreRights(rest)

			if not okay then
				AdminNeo.Notify(ply, "Не удалось восстановить: " .. tostring(reason), C.ErrorColor)
				return
			end

			AdminNeo.Log("восстановление прав", ply, nil, tostring(reason))
			AdminNeo.Notify(ply, "Права восстановлены из " .. tostring(reason), C.SuccessColor)

			if AdminNeo.SendMenuData then
				AdminNeo.SendMenuData(ply)
			end

			return
		end

		AdminNeo.Notify(ply, "Использование: !backup save | !backup restore latest", C.ErrorColor)
	end,
})

concommand.Add("adminneo_backup_save", function(ply)
	if IsValid(ply) and not AdminNeo.IsOwner(ply) then return end

	local name = AdminNeo.SnapshotRights("консоль")

	AdminNeo.Log("резервная копия", nil, nil, name)
	MsgN("[AdminNeo] Снимок прав сохранён: " .. name)
end)

concommand.Add("adminneo_backup_restore", function(ply, _, args)
	if IsValid(ply) and not AdminNeo.IsOwner(ply) then return end

	local okay, reason = AdminNeo.RestoreRights(args[1])

	if okay then
		AdminNeo.Log("восстановление прав", nil, nil, tostring(reason))
		MsgN("[AdminNeo] Права восстановлены из " .. tostring(reason))
	else
		MsgN("[AdminNeo] Не удалось восстановить: " .. tostring(reason))
	end
end)

timer.Simple(5, function()
	if #listBackups() == 0 then
		AdminNeo.SnapshotRights("первый запуск")
	end
end)

-- --------------------------------------------------------------------
--  sv_darkrp.lua — интеграция DarkRP
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

util.AddNetworkString("AdminNeo_DarkRP")

local function darkrpReady()
	return DarkRP ~= nil and RPExtraTeams ~= nil
end

net.Receive("AdminNeo_DarkRP", function(_, ply)
	if not IsValid(ply) then return end
	if not darkrpReady() then return end
	if AdminNeo.NetCooldown(ply, "darkrp", 1) then return end
	if not AdminNeo.HasPermission(ply, "darkrp") then return end

	local action = net.ReadString()
	local target = net.ReadEntity()

	if not IsValid(target) or not target:IsPlayer() then return end

	if action == "money" then
		local amount = net.ReadInt(32)

		if target.addMoney then
			pcall(function() target:addMoney(amount) end)
		end
	elseif action == "job" then
		local job = net.ReadUInt(16)

		if target.changeTeam then
			pcall(function() target:changeTeam(job, true) end)
		end
	end

	AdminNeo.Log("DarkRP: " .. action, ply, target, "")
end)
