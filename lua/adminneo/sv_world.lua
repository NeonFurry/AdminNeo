-- ======================================================================
--  AdminNeo — мир и зоны
--  Админ-база, джейл, бан-зона, клинап.
--
--  Разделы: sv_adminbase, sv_jailzone, sv_banpoint, sv_adminmode, sv_cleanup
-- ======================================================================

-- --------------------------------------------------------------------
--  sv_adminbase.lua — админ-база
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.AdminBase = AdminNeo.AdminBase or { enabled = true, pos = nil, ang = nil, map = "" }

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_AdminBaseSave")
util.AddNetworkString("AdminNeo_AdminBaseClear")
util.AddNetworkString("AdminNeo_AdminBaseGoto")
util.AddNetworkString("AdminNeo_AdminBaseReturn")
util.AddNetworkString("AdminNeo_AdminBaseSpawn")

AdminNeo.AccessRegistry = AdminNeo.AccessRegistry or {}
AdminNeo.AccessRegistry.abase = AdminNeo.AccessRegistry.abase or {
	group = "moderator",
	desc = "Телепорт на админ-базу",
	category = "Игроки",
}
AdminNeo.AccessRegistry.abaseset = AdminNeo.AccessRegistry.abaseset or {
	group = "superadmin",
	desc = "Настройка админ-базы",
	category = "Сервер",
}

local function validVector(value)
	if not istable(value) or #value < 3 then return nil end

	local x = tonumber(value[1])
	local y = tonumber(value[2])
	local z = tonumber(value[3])

	if not (x and y and z) then return nil end

	return { x, y, z }
end

local function validAngles(value)
	if not istable(value) or #value < 3 then return nil end

	local p = tonumber(value[1])
	local y = tonumber(value[2])
	local r = tonumber(value[3])

	if not (p and y and r) then return nil end

	return { p, y, r }
end

local function sanitizeGroups(list)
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

function AdminNeo.LoadAdminBase()
	AdminNeo.AdminBase = { enabled = true, pos = nil, ang = nil, map = "", groups = {} }

	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.adminbase)
	if not istable(data) then return false end

	local pos = validVector(data.pos)
	if not pos then return false end

	AdminNeo.AdminBase = {
		enabled = data.enabled ~= false,
		pos = pos,
		ang = validAngles(data.ang),
		map = tostring(data.map or ""),
		groups = sanitizeGroups(data.groups),
	}

	return true
end

function AdminNeo.SaveAdminBase()
	AdminNeo.SaveJsonFile(AdminNeo.Storage.adminbase, AdminNeo.AdminBase)
end

function AdminNeo.SetAdminBase(pos, ang, map, enabled)
	local groups = AdminNeo.AdminBase and AdminNeo.AdminBase.groups or {}

	AdminNeo.AdminBase = {
		enabled = enabled ~= false,
		pos = validVector(pos),
		ang = validAngles(ang),
		map = tostring(map or game.GetMap()),
		groups = groups,
	}

	AdminNeo.SaveAdminBase()
end

function AdminNeo.SetAdminBaseGroups(list)
	if not AdminNeo.AdminBase then
		AdminNeo.AdminBase = { enabled = true, pos = nil, ang = nil, map = "", groups = {} }
	end

	AdminNeo.AdminBase.groups = sanitizeGroups(list)
	AdminNeo.SaveAdminBase()
end

function AdminNeo.ClearAdminBase()
	AdminNeo.AdminBase = { enabled = false, pos = nil, ang = nil, map = "", groups = {} }
	AdminNeo.SaveAdminBase()
end

function AdminNeo.AdminBaseForMenu()
	local base = AdminNeo.AdminBase or {}

	return {
		enabled = base.enabled ~= false,
		map = base.map or "",
		pos = base.pos,
		ang = base.ang,
		groups = base.groups or {},
	}
end

function AdminNeo.CanUseAdminBase(ply)
	if not IsValid(ply) then return false end
	if AdminNeo.HasPermission(ply, "abase") then return true end

	local groups = AdminNeo.AdminBase and AdminNeo.AdminBase.groups
	if not istable(groups) or #groups == 0 then return false end

	local groupName = AdminNeo.GetGroupName(ply)

	for _, name in ipairs(groups) do
		if name == groupName then return true end
	end

	return false
end

function AdminNeo.TeleportToAdminBase(ply)
	if not IsValid(ply) then return false, "только для игрока" end

	local base = AdminNeo.AdminBase
	if not base or not base.pos then return false, "админ-база не настроена" end
	if base.enabled == false then return false, "админ-база выключена" end

	if base.map ~= "" and base.map ~= game.GetMap() then
		return false, "база сохранена для карты " .. base.map
	end

	if ply:InVehicle() then
		pcall(function() ply:ExitVehicle() end)
	end

	ply:SetPos(Vector(base.pos[1], base.pos[2], base.pos[3]))

	if base.ang then
		ply:SetEyeAngles(Angle(base.ang[1], base.ang[2], base.ang[3]))
	end

	return true
end

AdminNeo.RegisterCommand({
	name = "abase",
	aliases = { "adminbase", "ab" },
	category = "Игроки",
	usage = "",
	desc = "Телепорт на админ-базу",
	visible = function(ply)
		return AdminNeo.CanUseAdminBase(ply)
	end,
	fn = function(ply)
		if not IsValid(ply) then return end

		if not AdminNeo.CanUseAdminBase(ply) then
			AdminNeo.Notify(ply, "Нет доступа к админ-базе.", C.ErrorColor)
			return
		end

		local ok, err = AdminNeo.TeleportToAdminBase(ply)

		if not ok then
			AdminNeo.Notify(ply, err or "не удалось телепортироваться", C.ErrorColor)
			return
		end

		AdminNeo.Notify(ply, "Вы телепортированы на админ-базу.", C.SuccessColor)
	end,
})

AdminNeo.RegisterCommand({
	name = "abaseset",
	aliases = { "setadminbase", "abset" },
	permission = "abaseset",
	category = "Сервер",
	usage = "",
	desc = "Сохранить текущую позицию как админ-базу",
	fn = function(ply)
		if not IsValid(ply) then
			AdminNeo.Notify(nil, "Команду нужно выполнить от лица игрока.", C.ErrorColor)
			return
		end

		local pos = ply:GetPos()
		local ang = ply:EyeAngles()

		AdminNeo.SetAdminBase(
			{ pos.x, pos.y, pos.z },
			{ ang.p, ang.y, ang.r },
			game.GetMap(),
			true
		)

		AdminNeo.Log("админ-база", ply, nil, string.format("%s | %.0f %.0f %.0f", game.GetMap(), pos.x, pos.y, pos.z))
		AdminNeo.Notify(ply, "Админ-база сохранена на текущей позиции.", C.SuccessColor)
		AdminNeo.SendMenuData(ply)
	end,
})

AdminNeo.RegisterCommand({
	name = "abaseclear",
	aliases = { "adminbaseclear" },
	permission = "abaseset",
	category = "Сервер",
	usage = "",
	desc = "Удалить сохранённую админ-базу",
	fn = function(ply)
		AdminNeo.ClearAdminBase()
		AdminNeo.Log("админ-база", ply, nil, "очищена")

		if IsValid(ply) then
			AdminNeo.Notify(ply, "Админ-база очищена.", C.SuccessColor)
			AdminNeo.SendMenuData(ply)
		end
	end,
})

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

net.Receive("AdminNeo_AdminBaseSave", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "abasesave", 1) then return end

	if not AdminNeo.HasPermission(ply, "abaseset") then
		return fail(ply, "Недостаточно прав: abaseset")
	end

	local raw = net.ReadString()
	if #raw > 1000 then return end

	local payload = util.JSONToTable(raw or "")
	if not istable(payload) then return end

	local enabled = payload.enabled ~= false
	local base = AdminNeo.AdminBase or {}

	if payload.usePos then
		local pos = ply:GetPos()
		local ang = ply:EyeAngles()

		AdminNeo.SetAdminBase(
			{ pos.x, pos.y, pos.z },
			{ ang.p, ang.y, ang.r },
			game.GetMap(),
			enabled
		)
	else
		if not base.pos then
			return fail(ply, "Сначала сохраните позицию базы.")
		end

		AdminNeo.SetAdminBase(base.pos, base.ang, base.map, enabled)
	end

	if istable(payload.groups) then
		AdminNeo.SetAdminBaseGroups(payload.groups)
	end

	AdminNeo.Log("админ-база", ply, nil, payload.usePos and "позиция обновлена" or "настройки обновлены")
	AdminNeo.Notify(ply, "Настройки админ-базы сохранены.", C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

net.Receive("AdminNeo_AdminBaseClear", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "abaseclear", 2) then return end

	if not AdminNeo.HasPermission(ply, "abaseset") then
		return fail(ply, "Недостаточно прав: abaseset")
	end

	AdminNeo.ClearAdminBase()
	AdminNeo.Log("админ-база", ply, nil, "очищена")
	AdminNeo.Notify(ply, "Админ-база очищена.", C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

net.Receive("AdminNeo_AdminBaseGoto", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "abasegoto", 3) then return end

	if not AdminNeo.HasPermission(ply, "abase") then
		return fail(ply, "Недостаточно прав: abase")
	end

	ply.AdminNeo_BaseReturn = ply:GetPos()

	local ok, err = AdminNeo.TeleportToAdminBase(ply)

	if not ok then
		return fail(ply, err or "не удалось телепортироваться")
	end

	AdminNeo.Notify(ply, "Вы телепортированы на админ-базу.", C.SuccessColor)
end)

net.Receive("AdminNeo_AdminBaseReturn", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "abasereturn", 2) then return end

	if not AdminNeo.HasPermission(ply, "abase") then
		return fail(ply, "Недостаточно прав: abase")
	end

	local pos = ply.AdminNeo_BaseReturn

	if not pos then
		return fail(ply, "Нет сохранённой позиции для возврата")
	end

	ply.AdminNeo_BaseReturn = nil
	ply:SetPos(pos + Vector(0, 0, 2))
	ply:SetEyeAngles(Angle(0, ply:EyeAngles().yaw, 0))
	AdminNeo.Notify(ply, "Вы возвращены на прошлую позицию.", C.SuccessColor)
end)
net.Receive("AdminNeo_AdminBaseSpawn", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "abasespawn", 2) then return end

	if not AdminNeo.HasPermission(ply, "abase") then
		return fail(ply, "Недостаточно прав: abase")
	end

	local classes = { "info_player_start", "info_player_deathmatch", "gmod_player_start", "info_player_combine", "info_player_rebel" }
	local target = nil

	for _, class in ipairs(classes) do
		local found = ents.FindByClass(class)

		if #found > 0 then
			target = found[math.random(#found)]:GetPos()
			break
		end
	end

	if not target then
		target = Vector(0, 0, 64)
	end

	ply:SetPos(target + Vector(0, 0, 8))
	ply:SetVelocity(vector_origin)
	AdminNeo.Notify(ply, "Вы телепортированы на спавн.", C.SuccessColor)
end)

-- --------------------------------------------------------------------
--  sv_jailzone.lua — зона джейла
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
AdminNeo.JailZone = nil
AdminNeo.FloorLift = AdminNeo.FloorLift or 6
AdminNeo.JailHalf = 140
AdminNeo.JailHeight = 212

function AdminNeo.SaveJailSize()
	AdminNeo.SaveJsonFile("adminneo/jailsize.txt", {
		half = AdminNeo.JailHalf,
		height = AdminNeo.JailHeight,
	})
end

local jailSize = AdminNeo.DecodeJsonFile and AdminNeo.DecodeJsonFile("adminneo/jailsize.txt") or nil

if istable(jailSize) then
	AdminNeo.JailHalf = math.Clamp(tonumber(jailSize.half) or 140, 32, 1024)
	AdminNeo.JailHeight = math.Clamp(tonumber(jailSize.height) or 212, 64, 1024)
end

local C = AdminNeo.Config
local MARGIN = 6

util.AddNetworkString("AdminNeo_JailZoneInfo")
util.AddNetworkString("AdminNeo_JailInfo")
util.AddNetworkString("AdminNeo_JailRelease")

AdminNeo.AccessRegistry = AdminNeo.AccessRegistry or {}
AdminNeo.AccessRegistry.jailzone = AdminNeo.AccessRegistry.jailzone or {
	group = "superadmin",
	desc = "Джейл-зона (tool) и удержание игроков",
	category = "Наказания",
}

local function activeZone()
	local zone = AdminNeo.JailZone
	if not zone then return nil end
	if zone.map and zone.map ~= "" and zone.map ~= game.GetMap() then return nil end

	return zone
end

local function validTriple(value)
	if not istable(value) or #value < 3 then return nil end

	local x = tonumber(value[1])
	local y = tonumber(value[2])
	local z = tonumber(value[3])

	if not (x and y and z) then return nil end

	return { x, y, z }
end

function AdminNeo.LoadJailZone()
	AdminNeo.JailZone = nil

	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.jailzone)
	if not istable(data) then return false end

	local min = validTriple(data.min)
	local max = validTriple(data.max)

	if not (min and max) then return false end

	AdminNeo.JailZone = {
		min = min,
		max = max,
		map = tostring(data.map or ""),
	}

	return true
end

function AdminNeo.SaveJailZone()
	if not AdminNeo.JailZone then
		AdminNeo.SaveJsonFile(AdminNeo.Storage.jailzone, {})
		return
	end

	AdminNeo.SaveJsonFile(AdminNeo.Storage.jailzone, AdminNeo.JailZone)
end

function AdminNeo.SetJailZone(a, b)
	if type(a) ~= "Vector" or type(b) ~= "Vector" then
		return false, "нужны две точки"
	end

	local min = {
		math.min(a.x, b.x),
		math.min(a.y, b.y),
		math.min(a.z, b.z),
	}

	local max = {
		math.max(a.x, b.x),
		math.max(a.y, b.y),
		math.max(a.z, b.z),
	}

	if max[1] - min[1] < 32 or max[2] - min[2] < 32 then
		return false, "зона слишком маленькая"
	end

	if max[3] - min[3] < 64 then
		max[3] = min[3] + 96
	end

	AdminNeo.JailZone = {
		min = min,
		max = max,
		map = game.GetMap(),
	}

	AdminNeo.SaveJailZone()
	AdminNeo.BroadcastJailZone()

	return true
end

function AdminNeo.ClearJailZone()
	AdminNeo.JailZone = nil
	AdminNeo.SaveJailZone()
	AdminNeo.BroadcastJailZone()
end

function AdminNeo.IsInsideJailZone(pos)
	local zone = activeZone()
	if not zone then return true end

	local min, max = zone.min, zone.max

	return pos.x >= min[1] + MARGIN and pos.x <= max[1] - MARGIN
		and pos.y >= min[2] + MARGIN and pos.y <= max[2] - MARGIN
		and pos.z >= min[3] - 8 and pos.z <= max[3] - 8
end

function AdminNeo.ClampToJailZone(pos)
	local zone = activeZone()
	if not zone then return pos end

	local min, max = zone.min, zone.max

	return Vector(
		math.Clamp(pos.x, min[1] + MARGIN, max[1] - MARGIN),
		math.Clamp(pos.y, min[2] + MARGIN, max[2] - MARGIN),
		math.Clamp(pos.z, min[3] + (AdminNeo.FloorLift or 6), math.max(min[3], max[3] - 8))
	)
end

function AdminNeo.TeleportToJail(ply)
	if not IsValid(ply) then return false end

	local zone = activeZone()

	if zone then
		local center = Vector(
			(zone.min[1] + zone.max[1]) / 2,
			(zone.min[2] + zone.max[2]) / 2,
			zone.min[3] + 8
		)

		if ply:InVehicle() then
			pcall(function() ply:ExitVehicle() end)
		end

		ply:SetPos(center)
		return true
	end

	if AdminNeo.JailPos then
		pcall(function()
			ply:SetPos(AdminNeo.JailPos)
			if AdminNeo.JailAng then ply:SetEyeAngles(AdminNeo.JailAng) end
		end)

		return true
	end

	return false
end

hook.Add("SetupMove", "AdminNeo_JailZone", function(ply, mv)
	if not IsValid(ply) or not ply.AdminNeo_Jailed then return end
	if not activeZone() then return end

	local target = mv:GetOrigin()
	if AdminNeo.IsInsideJailZone(target) then return end

	mv:SetOrigin(AdminNeo.ClampToJailZone(target))
	mv:SetVelocity(Vector(0, 0, math.min(mv:GetVelocity().z, 0)))
end)

hook.Add("Tick", "AdminNeo_JailZone", function()
	if not activeZone() then return end

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and ply.AdminNeo_Jailed and ply:Alive() then
			local pos = ply:GetPos()

			if not AdminNeo.IsInsideJailZone(pos) then
				ply:SetPos(AdminNeo.ClampToJailZone(pos))
				ply:SetVelocity(Vector(0, 0, 0))
			end
		end
	end
end)

function AdminNeo.BroadcastJailZone(ply)
	net.Start("AdminNeo_JailZoneInfo")

	if AdminNeo.JailZone then
		local min = AdminNeo.JailZone.min
		local max = AdminNeo.JailZone.max

		net.WriteBool(true)
		net.WriteVector(Vector(min[1], min[2], min[3]))
		net.WriteVector(Vector(max[1], max[2], max[3]))
	else
		net.WriteBool(false)
	end

	if IsValid(ply) then
		net.Send(ply)
	else
		net.Broadcast()
	end
end

function AdminNeo.SendJailInfo(ply)
	if not IsValid(ply) then return end

	net.Start("AdminNeo_JailInfo")

	if ply.AdminNeo_Jailed then
		net.WriteBool(true)
		net.WriteString(tostring(ply.AdminNeo_JailAdminName or "?"))
		net.WriteString(tostring(ply.AdminNeo_JailAdminID or ""))
		net.WriteString(tostring(ply.AdminNeo_JailGroup or ""))
		net.WriteUInt(math.max(0, math.floor(ply.AdminNeo_JailUntil or 0)), 32)
		net.WriteString(tostring(ply.AdminNeo_JailReason or ""))
	else
		net.WriteBool(false)
	end

	net.Send(ply)
end

hook.Add("PlayerSpawn", "AdminNeo_JailZoneSpawn", function(ply)
	if not IsValid(ply) or not ply.AdminNeo_Jailed then return end

	timer.Simple(0.2, function()
		if IsValid(ply) and ply.AdminNeo_Jailed then
			AdminNeo.TeleportToJail(ply)
					AdminNeo.SendJailInfo(ply)
		end
	end)
end)

hook.Add("PlayerInitialSpawn", "AdminNeo_JailZoneSync", function(ply)
	timer.Simple(1, function()
		if not IsValid(ply) then return end

		AdminNeo.RestoreJailState(ply)
		AdminNeo.BroadcastJailZone(ply)
		AdminNeo.SendJailInfo(ply)

		if ply.AdminNeo_Jailed then
			AdminNeo.TeleportToJail(ply)
				end
	end)
end)

hook.Add("PlayerCanPickupWeapon", "AdminNeo_JailNoWeapons", function(ply)
	if IsValid(ply) and ply.AdminNeo_Jailed then
		return false
	end
end)

timer.Create("AdminNeo_JailStrip", 1, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and ply.AdminNeo_Jailed and ply:Alive() and #ply:GetWeapons() > 0 then
				end
	end
end)

function AdminNeo.SaveJailState()
	local out = {}

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and ply.AdminNeo_Jailed then
			out[ply:SteamID64()] = {
				name = ply:Nick(),
				untilTime = ply.AdminNeo_JailUntil or 0,
				admin = ply.AdminNeo_JailAdminName or "",
				adminid = ply.AdminNeo_JailAdminID or "",
				group = ply.AdminNeo_JailGroup or "",
				reason = ply.AdminNeo_JailReason or "",
			}
		end
	end

	AdminNeo.SaveJsonFile(AdminNeo.Storage.jailstate, out)
end

function AdminNeo.LoadJailState()
	local data = AdminNeo.DecodeJsonFile(AdminNeo.Storage.jailstate)
	if not istable(data) then return {} end

	return data
end

function AdminNeo.RestoreJailState(ply)
	if not IsValid(ply) then return end

	local data = AdminNeo.LoadJailState()
	local record = data[ply:SteamID64()]

	if not istable(record) then return end

	local untilTime = tonumber(record.untilTime) or 0

	if untilTime > 0 and untilTime <= os.time() then
		data[ply:SteamID64()] = nil
		AdminNeo.SaveJsonFile(AdminNeo.Storage.jailstate, data)
		return
	end

	ply.AdminNeo_Jailed = true
	ply.AdminNeo_JailAdminName = tostring(record.admin or "?")
	ply.AdminNeo_JailAdminID = tostring(record.adminid or "")
	ply.AdminNeo_JailGroup = tostring(record.group or "")
	ply.AdminNeo_JailReason = tostring(record.reason or "")
	ply.AdminNeo_JailUntil = untilTime

	if untilTime > 0 then
		timer.Create("AdminNeo_Jail_" .. ply:SteamID64(), math.max(1, untilTime - os.time()), 1, function()
			if IsValid(ply) then
				AdminNeo.UnjailPlayer(ply)
				AdminNeo.Notify(ply, "Срок тюрьмы истёк.", AdminNeo.Config.AccentColor)
			end
		end)
	end

	AdminNeo.SendJailInfo(ply)
end

function AdminNeo.GetJailedList()
	local list = {}

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and ply.AdminNeo_Jailed then
			list[#list + 1] = {
				name = ply:Nick(),
				steamid = ply:SteamID64(),
				admin = ply.AdminNeo_JailAdminName or "",
				adminid = ply.AdminNeo_JailAdminID or "",
				group = ply.AdminNeo_JailGroup or "",
				untilTime = ply.AdminNeo_JailUntil or 0,
			}
		end
	end

	return list
end

net.Receive("AdminNeo_JailRelease", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.HasPermission(ply, "jail") then
		return AdminNeo.Notify(ply, "Недостаточно прав: jail", AdminNeo.Config.ErrorColor)
	end

	local steamid = net.ReadString()
	local target = nil

	for _, candidate in ipairs(player.GetAll()) do
		if candidate:SteamID64() == steamid then
			target = candidate
			break
		end
	end

	if not IsValid(target) or not target.AdminNeo_Jailed then
		return AdminNeo.Notify(ply, "Игрок не найден или уже освобождён.", AdminNeo.Config.ErrorColor)
	end

	AdminNeo.UnjailPlayer(target)
	AdminNeo.Log("освобождение", ply, target, "через меню")
	AdminNeo.Notify(ply, "Игрок освобождён: " .. target:Nick(), AdminNeo.Config.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

hook.Add("PlayerInitialSpawn", "AdminNeo_JailZoneSync", function(ply)
	timer.Simple(2, function()
		if IsValid(ply) and AdminNeo.BroadcastJailZone then
			AdminNeo.BroadcastJailZone(ply)
		end
	end)
end)

-- --------------------------------------------------------------------
--  sv_banpoint.lua — зона бана, клетки и пол
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config
local FILE = "adminneo/banpos.txt"

util.AddNetworkString("AdminNeo_BanInfo")
util.AddNetworkString("AdminNeo_BanPreview")
util.AddNetworkString("AdminNeo_ZoneShow")

AdminNeo.BanPoint = nil
AdminNeo.BanAng = nil

local function notify(ply, text, color)
	if AdminNeo.Notify then
		AdminNeo.Notify(ply, text, color)
	end
end

function AdminNeo.LoadBanPoint()
	local data = AdminNeo.DecodeJsonFile(FILE)
	if not istable(data) then return false end

	if istable(data.pos) then
		AdminNeo.BanPoint = Vector(tonumber(data.pos[1]) or 0, tonumber(data.pos[2]) or 0, tonumber(data.pos[3]) or 0)
	end

	AdminNeo.BanHalf = math.Clamp(tonumber(data.half) or 140, 32, 1024)
	AdminNeo.BanHeight = math.Clamp(tonumber(data.height) or 220, 64, 1024)

	if istable(data.ang) then
		AdminNeo.BanAng = Angle(tonumber(data.ang[1]) or 0, tonumber(data.ang[2]) or 0, tonumber(data.ang[3]) or 0)
	end

	return AdminNeo.BanPoint ~= nil
end

function AdminNeo.SaveBanPoint()
	if not AdminNeo.BanPoint then return end

	local pos = AdminNeo.BanPoint
	local ang = AdminNeo.BanAng or Angle(0, 0, 0)

	AdminNeo.SaveJsonFile(FILE, {
		pos = { pos.x, pos.y, pos.z },
		ang = { ang.p, ang.y, ang.r },
		half = AdminNeo.BanHalf,
		height = AdminNeo.BanHeight,
	})
end


local FLOOR_MODEL = "models/hunter/plates/plate2x2.mdl"
local Floors = {}

local function removeZoneFloor(key)
	local entry = Floors[key]

	if entry and IsValid(entry.ent) then
		entry.ent:Remove()
	end

	Floors[key] = nil
end

function AdminNeo.RemoveZoneFloor(key)
	removeZoneFloor(key)
end

local function toVector(value)
	if not value then return nil end

	return Vector(value[1] or value.x, value[2] or value.y, value[3] or value.z)
end

function AdminNeo.EnsureZoneFloor(key, minV, maxV)
	if not minV or not maxV then return end

	local entry = Floors[key]

	if entry and IsValid(entry.ent) and entry.min == minV and entry.max == maxV then
		return
	end

	removeZoneFloor(key)

	if not file.Exists(FLOOR_MODEL, "GAME") then return end

	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return end

	ent:SetModel(FLOOR_MODEL)

	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local sizeX = math.max(1, maxV.x - minV.x)
	local sizeY = math.max(1, maxV.y - minV.y)
	local scale = math.max(sizeX / math.max(1, maxs.x - mins.x), sizeY / math.max(1, maxs.y - mins.y))

	ent:SetModelScale(math.max(scale, 0.01), 0)
	local halfZ = math.abs(maxs.z) * math.max(scale, 0.01)
	ent:SetPos(Vector((minV.x + maxV.x) / 2, (minV.y + maxV.y) / 2, minV.z + (AdminNeo.FloorLift or 6) - halfZ))
	ent:Spawn()

	ent:SetNoDraw(true)
	ent:SetCollisionGroup(COLLISION_GROUP_NONE)
	ent:SetSolid(SOLID_BBOX)
	ent:SetMoveType(MOVETYPE_NONE)

	local phys = ent:GetPhysicsObject()

	if IsValid(phys) then
		phys:EnableMotion(false)
		phys:Sleep()
	end

	Floors[key] = { ent = ent, min = minV, max = maxV }
end

hook.Add("ShouldCollide", "AdminNeo_ZoneFloors", function(a, b)
	local floorEnt = nil

	for _, entry in pairs(Floors) do
		if IsValid(entry.ent) and (entry.ent == a or entry.ent == b) then
			floorEnt = entry.ent
			break
		end
	end

	if not floorEnt then return end

	local other = (a == floorEnt) and b or a

	if not IsValid(other) or not other:IsPlayer() then
		return false
	end

	return other.AdminNeo_Jailed == true or other.AdminNeo_Banned ~= nil
end)


local CAGE_FLOOR_MODELS = {
	"models/props_phx/construct/metal_plate4x4.mdl",
	"models/hunter/plates/plate4x4.mdl",
	"models/hunter/plates/plate2x2.mdl",
}

local function pickFloorModel()
	for _, model in ipairs(CAGE_FLOOR_MODELS) do
		if file.Exists(model, "GAME") then
			return model
		end
	end

	return nil
end
local CageEnts = {}
local CageBounds = {}

local function clearCage(key)
	for _, ent in ipairs(ents.FindByClass("prop_physics")) do
		if IsValid(ent) and ent.AdminNeoCageKey == key then
			ent:Remove()
		end
	end

	for _, ent in ipairs(CageEnts[key] or {}) do
		if IsValid(ent) then
			ent:Remove()
		end
	end

	CageEnts[key] = nil
end

local function cagePart(model, pos, ang, scale, key)
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return nil end

	ent:SetModel(model)
	ent:SetPos(pos)
	ent:SetAngles(ang or Angle(0, 0, 0))
	ent:SetModelScale(scale or 1, 0)
	ent:Spawn()

	ent.AdminNeoCageKey = key
	ent.AdminNeoCage = true

	ent:SetSolid(SOLID_NONE)
	ent:SetMoveType(MOVETYPE_NONE)
	ent:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)

	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(false)
	end

	return ent
end

function AdminNeo.BuildZoneCage(key, minV, maxV)
	if not minV or not maxV then
		CageBounds[key] = nil
		clearCage(key)
		return
	end

	local prev = CageBounds[key]

	if prev and prev.min == minV and prev.max == maxV and IsValid((CageEnts[key] or {})[1]) then
		return
	end

	clearCage(key)
	CageBounds[key] = { min = minV, max = maxV }

	local model = pickFloorModel()
	if not model then return end

	local function obb(path)
		local probe = ents.Create("prop_physics")
		if not IsValid(probe) then return nil end

		probe:SetModel(path)
		local mins, maxs = probe:OBBMins(), probe:OBBMaxs()
		probe:Remove()

		return mins, maxs
	end

	local pmins, pmaxs = obb(model)
	if not pmins then return end

	local list = {}
	local sx = math.max(1, maxV.x - minV.x)
	local sy = math.max(1, maxV.y - minV.y)

	local pw = math.max(1, pmaxs.x - pmins.x)
	local pd = math.max(1, pmaxs.y - pmins.y)

	local nx = math.Clamp(math.ceil(sx / pw), 1, 6)
	local ny = math.Clamp(math.ceil(sy / pd), 1, 6)
	local stepX = sx / nx
	local stepY = sy / ny
	local scale = math.max(stepX / pw, stepY / pd)
	scale = math.Clamp(scale, 0.05, 20)

	for ix = 1, nx do
		for iy = 1, ny do
			local x = minV.x + stepX * (ix - 0.5)
			local y = minV.y + stepY * (iy - 0.5)

			list[#list + 1] = cagePart(model, Vector(x, y, minV.z + (AdminNeo.FloorLift or 6) - pmaxs.z * scale), Angle(0, 0, 0), scale, key)
			list[#list + 1] = cagePart(model, Vector(x, y, maxV.z - pmins.z * scale), Angle(0, 0, 0), scale, key)
		end
	end
	CageEnts[key] = list
end
local banZone

local function sendBanPreview(ply)
	if not IsValid(ply) or not AdminNeo.BanPoint then return end

	local min, max = banZone()
	if not min then return end

	net.Start("AdminNeo_BanPreview")
		net.WriteVector(min)
		net.WriteVector(max)
	net.Send(ply)
end

local function sendZoneShow(ply)
	if not IsValid(ply) then return end

	local jail = AdminNeo.JailZone
	local jmin = jail and toVector(jail.min)
	local jmax = jail and toVector(jail.max)

	local bmin, bmax = banZone()

	net.Start("AdminNeo_ZoneShow")
		net.WriteBool(jmin ~= nil and jmax ~= nil)

		if jmin and jmax then
			net.WriteVector(jmin)
			net.WriteVector(jmax)
		end

		net.WriteBool(bmin ~= nil)

		if bmin and bmax then
			net.WriteVector(bmin)
			net.WriteVector(bmax)
		end
	net.Send(ply)
end

local function sendBanInfo(ply, active)
	if not IsValid(ply) then return end

	local info = active and ply.AdminNeo_Banned or nil

	net.Start("AdminNeo_BanInfo")
		net.WriteBit(active and true or false)
		net.WriteString(util.TableToJSON(info or {}))
	net.Send(ply)
end

AdminNeo.BanHalf = 140
AdminNeo.BanHeight = 220

banZone = function()
	if not AdminNeo.BanPoint then return nil end

	local point = AdminNeo.BanPoint

	local half = tonumber(AdminNeo.BanHalf) or 140
	local height = tonumber(AdminNeo.BanHeight) or 220

	return point - Vector(half, half, -2), point + Vector(half, half, height)
end

local function clampToBanZone(pos)
	local min, max = banZone()
	if not min then return pos end

	return Vector(
		math.Clamp(pos.x, min.x + 4, max.x - 4),
		math.Clamp(pos.y, min.y + 4, max.y - 4),
		math.min(pos.z, math.max(min.z, max.z - 8))
	)
end

hook.Add("SetupMove", "AdminNeo_BanZone", function(ply, mv)
	if not ply.AdminNeo_Banned then return end

	mv:SetOrigin(clampToBanZone(mv:GetOrigin()))
end)

hook.Add("Tick", "AdminNeo_BanZone", function()
	for _, ply in ipairs(player.GetAll()) do
		if ply.AdminNeo_Banned then
			local pos = ply:GetPos()
			local clamped = clampToBanZone(pos)

			ply:SetPos(clamped)

			local vel = ply:GetVelocity()

			if vel.z ~= 0 then
				ply:SetVelocity(Vector(vel.x, vel.y, 0))
			end
		end
	end
end)

function AdminNeo.SaveWeapons(ply, key)
	if not IsValid(ply) then return end

	ply.AdminNeo_SavedWeapons = ply.AdminNeo_SavedWeapons or {}

	if ply.AdminNeo_SavedWeapons[key] then return end

	local list = {}

	for _, wep in ipairs(ply:GetWeapons()) do
		if IsValid(wep) then
			list[#list + 1] = wep:GetClass()
		end
	end

	ply.AdminNeo_SavedWeapons[key] = list
end

function AdminNeo.RestoreWeapons(ply, key)
	if not IsValid(ply) then return end

	local store = ply.AdminNeo_SavedWeapons
	local list = store and store[key]

	if not list then return end

	store[key] = nil

	for _, class in ipairs(list) do
		if class and class ~= "" and not ply:HasWeapon(class) then
			pcall(function() ply:Give(class) end)
		end
	end
end

function AdminNeo.HolsterWeapons(ply)
	if not IsValid(ply) then return end

	local wep = ply:GetActiveWeapon()
	if not IsValid(wep) then return end

	pcall(function() wep:Holster() end)
	pcall(function() ply:SetActiveWeapon(NULL) end)
end

function AdminNeo.TeleportToSpawn(ply)
	if not IsValid(ply) then return end

	local classes = { "info_player_start", "info_player_deathmatch", "gmod_player_start", "info_player_combine", "info_player_rebel" }
	local target = nil

	for _, class in ipairs(classes) do
		local found = ents.FindByClass(class)

		if #found > 0 then
			target = found[math.random(#found)]:GetPos()
			break
		end
	end

	if not target then
		target = Vector(0, 0, 64)
	end

	ply:SetPos(target + Vector(0, 0, 8))
	ply:SetVelocity(vector_origin)
end

function AdminNeo.SendToBanPoint(ply, record)
	if not IsValid(ply) then return false end
	if not AdminNeo.BanPoint then return false end

	if ply.AdminNeo_Jailed and AdminNeo.UnjailPlayer then
		AdminNeo.UnjailPlayer(ply)
	end

	ply.AdminNeo_BanReturn = ply.AdminNeo_BanReturn or ply:GetPos()

	AdminNeo.HolsterWeapons(ply)

	ply:SetPos(Vector(AdminNeo.BanPoint.x, AdminNeo.BanPoint.y, AdminNeo.BanPoint.z + (AdminNeo.FloorLift or 6) + 2))

	if AdminNeo.BanAng then
		pcall(function() ply:SetEyeAngles(AdminNeo.BanAng) end)
	end


	local min, max = banZone()

	local info = {
		steamid = ply:SteamID64(),
		pos = { min.x + (tonumber(AdminNeo.BanHalf) or 140), min.y + (tonumber(AdminNeo.BanHalf) or 140), min.z },
		min = min and { min.x, min.y, min.z } or nil,
		max = max and { max.x, max.y, max.z } or nil,
		admin = (record and record.admin_name) or "?",
		reason = (record and record.reason) or "",
		expires = (record and record.expires) or 0,
	}

	if record and record.created then
		info.created = record.created
	end

	ply.AdminNeo_Banned = info
	sendBanInfo(ply, true)

	local remaining = 0

	if record and record.expires and record.expires > 0 then
		remaining = math.max(0, record.expires - os.time())
	end

	timer.Remove("AdminNeo_BanPoint_" .. ply:SteamID64())

	if remaining > 0 then
		timer.Create("AdminNeo_BanPoint_" .. ply:SteamID64(), remaining, 1, function()
			if IsValid(ply) then
				AdminNeo.ReleaseFromBanPoint(ply)
			end
		end)
	end

	return true
end

function AdminNeo.ReleaseFromBanPoint(ply)
	if not IsValid(ply) then return false end

	ply.AdminNeo_Banned = nil
	pcall(function() ply:Freeze(false) end)

	ply.AdminNeo_BanReturn = nil
	AdminNeo.TeleportToSpawn(ply)

	sendBanInfo(ply, false)
	timer.Remove("AdminNeo_BanPoint_" .. ply:SteamID64())
	return true
end

function AdminNeo.ReleaseBanBySteamID(steamid)
	if not steamid then return end

	for _, ply in ipairs(player.GetAll()) do
		if ply:SteamID64() == steamid then
			AdminNeo.ReleaseFromBanPoint(ply)
		end
	end
end

hook.Add("PlayerSpawn", "AdminNeo_BanPointSpawn", function(ply)
	if not AdminNeo.BanPoint then return end
	if not AdminNeo.GetActiveBan then return end

	local ban = AdminNeo.GetActiveBan(ply:SteamID64())
	if not ban then return end

	timer.Simple(0, function()
		if IsValid(ply) then
			AdminNeo.SendToBanPoint(ply, ban)
		end
	end)
end)

AdminNeo.RegisterCommand({
	name = "banpos",
	permission = "banpos",
	usage = "",
	desc = "Задать точку для забаненных (только Superadmin)",
	fn = function(ply)
		if not IsValid(ply) then return end

		local group = AdminNeo.GetGroupName and AdminNeo.GetGroupName(ply) or "user"

		if group ~= "superadmin" and group ~= "owner" then
			return notify(ply, "Точку бана может задать только Superadmin.", C.ErrorColor)
		end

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
		AdminNeo.BanPoint = pos
		AdminNeo.BanAng = ply:EyeAngles()
		AdminNeo.SaveBanPoint()
		AdminNeo.Log("точка бана", ply, nil, "")

		for _, target in ipairs(player.GetAll()) do
			if target.AdminNeo_Banned then
				local ban = AdminNeo.GetActiveBan and AdminNeo.GetActiveBan(target:SteamID64())
				AdminNeo.SendToBanPoint(target, ban)
			end
		end

		notify(ply, "Точка бана сохранена.", C.SuccessColor)
		sendBanPreview(ply)
	end,
})

AdminNeo.LoadBanPoint()
timer.Create("AdminNeo_ZoneFloorsSync", 2, 0, function()
	if AdminNeo.BanPoint then
		local point = AdminNeo.BanPoint
		local half = tonumber(AdminNeo.BanHalf) or 140
		local height = tonumber(AdminNeo.BanHeight) or 220



		AdminNeo.EnsureZoneFloor("ban", point - Vector(half, half, 0), point + Vector(half, half, height))
		AdminNeo.BuildZoneCage("ban", point - Vector(half, half, 0), point + Vector(half, half, height))
	else
		AdminNeo.RemoveZoneFloor("ban")
		AdminNeo.BuildZoneCage("ban")
	end

	if AdminNeo.JailZone then
		local min = toVector(AdminNeo.JailZone.min)
		local max = toVector(AdminNeo.JailZone.max)

		if min and max then

			AdminNeo.EnsureZoneFloor("jail", min, max)
			AdminNeo.BuildZoneCage("jail", min, max)
		else
			AdminNeo.RemoveZoneFloor("jail")
			AdminNeo.BuildZoneCage("jail")
		end
	else
		AdminNeo.RemoveZoneFloor("jail")
		AdminNeo.BuildZoneCage("jail")
	end
end)
AdminNeo.RegisterCommand({
	name = "bansize",
	permission = "banpos",
	usage = "<полуширина> [высота]",
	desc = "Изменить размер зоны бана (только Superadmin)",
	fn = function(ply, args)
		if not IsValid(ply) then return end

		local group = AdminNeo.GetGroupName and AdminNeo.GetGroupName(ply) or "user"

		if group ~= "superadmin" and group ~= "owner" then
			return notify(ply, "Размер зоны бана может менять только Superadmin.", C.ErrorColor)
		end

		local half, height = string.match(string.Trim(args or ""), "^(%d+)%s*(%d*)")

		if not half then
			return notify(ply, "Использование: !bansize <полуширина> [высота]", C.ErrorColor)
		end

		AdminNeo.BanHalf = math.Clamp(tonumber(half) or 140, 32, 1024)

		if tonumber(height) then
			AdminNeo.BanHeight = math.Clamp(tonumber(height), 64, 1024)
		end

		AdminNeo.SaveBanPoint()

		for _, target in ipairs(player.GetAll()) do
			if target.AdminNeo_Banned then
				local ban = AdminNeo.GetActiveBan and AdminNeo.GetActiveBan(target:SteamID64())
				AdminNeo.SendToBanPoint(target, ban)
			end
		end

		notify(ply, string.format("Зона бана: %.0f x %.0f x %.0f", AdminNeo.BanHalf * 2, AdminNeo.BanHalf * 2, AdminNeo.BanHeight), C.SuccessColor)
		sendBanPreview(ply)
	end,
})
timer.Create("AdminNeo_ZoneShowSync", 5, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		if AdminNeo.HasPermission(ply, "banpos") or AdminNeo.HasPermission(ply, "jailzone") then
			sendZoneShow(ply)
		end
	end
end)
concommand.Add("adminneo_cagecleanup", function(ply)
	if IsValid(ply) and not AdminNeo.IsOwner(ply) then return end

	local removed = 0

	for _, ent in ipairs(ents.FindByClass("prop_physics")) do
		if IsValid(ent) and ent.AdminNeoCage then
			ent:Remove()
			removed = removed + 1
		end
	end

	if IsValid(ply) then
		AdminNeo.Notify(ply, "Удалено пропов клетки: " .. removed, AdminNeo.Config.SuccessColor)
	end
end)

timer.Simple(3, function()
	for _, ent in ipairs(ents.FindByClass("prop_physics")) do
		if IsValid(ent) and ent.AdminNeoCage and not CageEnts.ban and not CageEnts.jail then
			ent:Remove()
		end
	end
end)
hook.Add("PlayerSwitchWeapon", "AdminNeo_CageWeapons", function(ply)
	if ply.AdminNeo_Jailed or ply.AdminNeo_Banned then
		return true
	end
end)

hook.Add("PlayerCanPickupWeapon", "AdminNeo_CagePickup", function(ply)
	if ply.AdminNeo_Jailed or ply.AdminNeo_Banned then
		return false
	end
end)

hook.Add("PlayerBindPress", "AdminNeo_CageAttack", function(ply, bind)
	if (ply.AdminNeo_Jailed or ply.AdminNeo_Banned) and (bind == "+attack" or bind == "+attack2") then
		return true
	end
end)
hook.Add("GetFallDamage", "AdminNeo_CageFallDamage", function(ply)
	if IsValid(ply) and (ply.AdminNeo_Jailed or ply.AdminNeo_Banned) then
		return 0
	end
end)
timer.Create("AdminNeo_BanReleaseCheck", 1, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		if ply.AdminNeo_Banned then
			local ban = AdminNeo.GetActiveBan and AdminNeo.GetActiveBan(ply:SteamID64())

			if not ban then
				AdminNeo.ReleaseFromBanPoint(ply)
			end
		end
	end
end)
util.AddNetworkString("AdminNeo_StatusSync")

function AdminNeo.SendBanInfo(ply)
	if IsValid(ply) then
		sendBanInfo(ply, ply.AdminNeo_Banned ~= nil)
	end
end

net.Receive("AdminNeo_StatusSync", function(_, ply)
	if not IsValid(ply) then return end
	if AdminNeo.NetCooldown(ply, "statussync", 2) then return end

	if AdminNeo.SendJailInfo then
		AdminNeo.SendJailInfo(ply)
	end

	AdminNeo.SendBanInfo(ply)
end)
timer.Create("AdminNeo_CageHolster", 0.5, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		if (ply.AdminNeo_Jailed or ply.AdminNeo_Banned) and IsValid(ply:GetActiveWeapon()) then
			AdminNeo.HolsterWeapons(ply)
		end
	end
end)

-- --------------------------------------------------------------------
--  sv_adminmode.lua — режим админа
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config
local STATE = {}

local function remember(ply)
	return {
		god = ply:HasGodMode(),
		color = ply:GetColor(),
		moveType = ply:GetMoveType(),
	}
end

function AdminNeo.SetAdminMode(ply, enabled)
	if not IsValid(ply) then return false end

	if enabled then
		if STATE[ply] then return true end

		STATE[ply] = remember(ply)

		ply:GodEnable()
		ply:SetNoTarget(true)
		ply:SetColor(Color(255, 255, 255, 0))

		pcall(function() ply:SetMoveType(MOVETYPE_NOCLIP) end)

		ply.AdminNeo_AdminMode = true

		return true
	end

	local saved = STATE[ply]
	STATE[ply] = nil
	ply.AdminNeo_AdminMode = nil

	if not IsValid(ply) then return true end

	pcall(function() ply:SetMoveType(saved and saved.moveType or MOVETYPE_WALK) end)
	ply:SetColor(saved and saved.color or Color(255, 255, 255, 255))
	ply:SetNoTarget(false)

	if not (saved and saved.god) then
		ply:GodDisable()
	end

	return true
end

function AdminNeo.ToggleAdminMode(ply)
	if not IsValid(ply) then return false, false end

	local enabled = not STATE[ply]
	AdminNeo.SetAdminMode(ply, enabled)

	return true, enabled
end

hook.Add("PlayerDeath", "AdminNeo_AdminModeDeath", function(ply)
	if STATE[ply] then
		AdminNeo.SetAdminMode(ply, false)
	end
end)

hook.Add("PlayerDisconnected", "AdminNeo_AdminModeLeave", function(ply)
	STATE[ply] = nil
end)

AdminNeo.RegisterCommand({
	name = "adminmode",
	aliases = { "amode", "admin_mod" },
	permission = "adminmode",
	minLevel = 70,
	usage = "",
	desc = "Включить или выключить админ-мод (god, невидимость, noclip)",
	fn = function(ply)
		if not IsValid(ply) then
			MsgN("[AdminNeo] adminmode доступен только игрокам.")
			return
		end

		local _, enabled = AdminNeo.ToggleAdminMode(ply)

		if enabled then
			AdminNeo.Notify(ply, "Админ-мод включён: god, невидимость, noclip. Выключить: !adminmode", C.SuccessColor, true)
			AdminNeo.Log("админ-мод включён", ply, nil, "")
		else
			AdminNeo.Notify(ply, "Админ-мод выключен.", C.AccentColor)
			AdminNeo.Log("админ-мод выключен", ply, nil, "")
		end
	end,
})

concommand.Add("adminneo_adminmode", function(ply)
	if not IsValid(ply) then return end
	if not AdminNeo.CanUse(ply, "adminmode", 70) then return end

	AdminNeo.ToggleAdminMode(ply)
end)

-- --------------------------------------------------------------------
--  sv_cleanup.lua — очистка карты
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

util.AddNetworkString("AdminNeo_Cleanup")

function AdminNeo.CleanupList()
	local list = {}

	local ok, items = pcall(cleanup.GetList)
	if not ok or not istable(items) then return list end

	for _, item in ipairs(items) do
		if istable(item) then
			local id = item.id or item[1]
			local name = item.name or item[2]

			if id then
				local count = 0

				for _, entity in ipairs(ents.GetAll()) do
					if IsValid(entity) and entity.Cleanup and entity.Cleanup[id] then
						count = count + 1
					end
				end

				list[#list + 1] = {
					id = tostring(id),
					name = tostring(name or id),
					count = count,
				}
			end
		end
	end

	table.sort(list, function(a, b) return a.name < b.name end)

	return list
end

function AdminNeo.RunCleanupType(id)
	id = tostring(id or "")
	local removed = 0

	if id == "" then return removed end

	for _, entity in ipairs(ents.GetAll()) do
		if IsValid(entity) and not entity:IsPlayer() and entity.Cleanup and entity.Cleanup[id] then
			entity:Remove()
			removed = removed + 1
		end
	end

	return removed
end

net.Receive("AdminNeo_Cleanup", function(_, ply)
	if not IsValid(ply) then return end

	if not AdminNeo.CanUse(ply, "cleanup", 70) then
		AdminNeo.Notify(ply, "Недостаточно прав для очистки карты.", C.ErrorColor)
		return
	end

	local id = net.ReadString()

	if id == "" or #id > 64 then return end

	local removed = 0

	if id == "all" then
		for _, item in ipairs(AdminNeo.CleanupList()) do
			removed = removed + AdminNeo.RunCleanupType(item.id)
		end
	else
		removed = AdminNeo.RunCleanupType(id)
	end

	AdminNeo.Log("очистка", ply, nil, string.format("%s: удалено %d", id, removed))
	AdminNeo.Notify(ply, string.format("Очистка «%s»: удалено %d", id ~= "all" and id or "все типы", removed), C.SuccessColor)
	AdminNeo.SendMenuData(ply)
end)

AdminNeo.RegisterCommand({
	name = "cleanup",
	permission = "cleanup",
	usage = "[тип | all]",
	desc = "Очистить объекты определённого типа",
	fn = function(ply, args)
		local id = string.lower(string.Trim(args or ""))

		if id == "" or id == "yes" then
			local removed = 0

			for _, entity in ipairs(ents.GetAll()) do
				if IsValid(entity) and not entity:IsPlayer() and IsValid(entity:GetOwner()) then
					entity:Remove()
					removed = removed + 1
				end
			end

			AdminNeo.Log("полная очистка", ply, nil, "удалено: " .. removed)
			AdminNeo.Notify(ply, "Удалено объектов: " .. removed, C.SuccessColor)
			return
		end

		if id == "all" then
			local removed = 0

			for _, item in ipairs(AdminNeo.CleanupList()) do
				removed = removed + AdminNeo.RunCleanupType(item.id)
			end

			AdminNeo.Log("очистка всех типов", ply, nil, "удалено: " .. removed)
			AdminNeo.Notify(ply, "Удалено объектов: " .. removed, C.SuccessColor)
			return
		end

		local known = false

		for _, item in ipairs(AdminNeo.CleanupList()) do
			if item.id == id then
				known = true
				break
			end
		end

		if not known then
			AdminNeo.Notify(ply, "Неизвестный тип очистки.", C.ErrorColor)
			return
		end

		local removed = AdminNeo.RunCleanupType(id)

		AdminNeo.Log("очистка", ply, nil, string.format("%s: удалено %d", id, removed))
		AdminNeo.Notify(ply, string.format("Очистка «%s»: удалено %d", id, removed), C.SuccessColor)
	end,
})
