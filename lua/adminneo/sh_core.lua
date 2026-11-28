-- ======================================================================
--  AdminNeo — ядро (shared)
--  Конфигурация и общие утилиты для клиента и сервера.
--
--  Разделы: sh_config, sh_util
-- ======================================================================

-- --------------------------------------------------------------------
--  sh_config.lua — конфиг: цвета, лимиты, каталог прав, серверные настройки
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

AdminNeo.Config = {
	Prefix = "AdminNeo",
	PrefixColor = Color(80, 180, 255),
	AccentColor = Color(255, 200, 70),
	SuccessColor = Color(120, 220, 130),
	ErrorColor = Color(255, 90, 90),

	DefaultGroup = "user",
	OwnerGroupName = "owner",
	OwnerLevel = 100,
	OwnerSteamIDs = {},
	ApplyDefaultPermissions = true,
	UseGModUsergroup = true,
	ProtectEqualLevel = true,
	SyncGModUsergroup = true,
	EasyChatCompat = true,

	DefaultBanMinutes = 0,
	MaxBanMinutes = 525600,

	LogRetentionDays = 30,
	LogMaxRows = 50000,
	LogToConsole = true,
	LogConnections = true,

	CommandRateLimit = 12,
	CommandRateWindow = 5,

	MaxReasonLength = 140,
	ChatTags = true,
	HideChatCommands = true,
	ChatCommandPrefixes = { "!", "/" },
	GroupsFile = "adminneo/groups.txt",

	TeamIndexBase = 100,
	TeamMaxCount = 32,
}

AdminNeo.TeamKeys = {
	"health",
	"maxHealth",
	"armor",
	"gravity",
	"jumpPower",
	"runSpeed",
	"walkSpeed",
	"duckSpeed",
	"unDuckSpeed",
	"stepSize",
	"model",
}

AdminNeo.TeamDefaults = {
	health = { 100, 1, 100000 },
	maxHealth = { 100, 1, 100000 },
	armor = { 0, 0, 255 },
	gravity = { 1, 0.01, 10 },
	jumpPower = { 200, 0, 2000 },
	runSpeed = { 500, 1, 3000 },
	walkSpeed = { 250, 1, 3000 },
	duckSpeed = { 0.3, 0.01, 2 },
	unDuckSpeed = { 0.2, 0.01, 2 },
	stepSize = { 18, 0, 512 },
	model = { "", nil, nil },
}

AdminNeo.GroupDefaults = {
	user = {
		title = "Игрок",
		color = { 190, 190, 190 },
		level = 0,
		perms = {},
	},
	vip = {
		title = "VIP",
		color = { 255, 215, 90 },
		level = 10,
		perms = { "god", "noclip" },
	},
	moderator = {
		title = "Модератор",
		color = { 110, 200, 255 },
		level = 50,
		perms = {
			"kick", "gag", "mute", "slay", "freeze", "noclip", "tp", "bring", "return", "logs",
			"jail", "unjail", "jailtp", "blind", "unblind", "slap", "speed", "send",
			"asay", "psay", "votekick", "abase",
		},
	},
	admin = {
		title = "Администратор",
		color = { 120, 230, 140 },
		level = 70,
		inherits = "moderator",
		perms = {
			"ban", "banid", "unban", "bans", "god", "hp", "armor", "strip", "ignite", "extinguish",
			"respawn", "give", "clean", "slayall", "adminmode",
			"cloak", "uncloak", "tsay", "csay", "motd", "sound", "votemap", "voteban", "jailpos",
		},
	},
	superadmin = {
		title = "Суперадмин",
		color = { 255, 185, 70 },
		level = 90,
		inherits = "admin",
		perms = {
			"setgroup", "removeuser", "groups", "teams", "reload", "cleanup", "settings",
			"userallow", "userdeny", "map", "cexec", "rcon", "loadout", "abaseset", "jailzone", "banpos", "darkrp",
		},
	},
	owner = {
		title = "Владелец",
		color = { 255, 80, 80 },
		level = 100,
		inherits = "superadmin",
		perms = { "*" },
	},
}

AdminNeo.Config.MotdOnJoin = true
AdminNeo.Config.MotdDelay = 2

AdminNeo.ServerSettings = {
	{ cvar = "sbox_noclip", label = "Noclip игрокам", type = "bool", category = "Песочница" },
	{ cvar = "sbox_godmode", label = "Godmode игрокам", type = "bool", category = "Песочница" },
	{ cvar = "sbox_weapons", label = "Спавн оружия", type = "bool", category = "Песочница" },
	{ cvar = "sbox_props", label = "Спавн пропов", type = "bool", category = "Песочница" },
	{ cvar = "sbox_plpldamage", label = "Урон между игроками", type = "bool", category = "Песочница" },

	{ cvar = "sbox_maxprops", label = "Максимум пропов", type = "number", min = 0, max = 5000, category = "Лимиты" },
	{ cvar = "sbox_maxragdolls", label = "Максимум рэгдоллов", type = "number", min = 0, max = 5000, category = "Лимиты" },
	{ cvar = "sbox_maxeffects", label = "Максимум эффектов", type = "number", min = 0, max = 5000, category = "Лимиты" },
	{ cvar = "sbox_maxvehicles", label = "Максимум машин", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxballoons", label = "Максимум шаров", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxbuttons", label = "Максимум кнопок", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxdynamite", label = "Максимум динамита", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxlamps", label = "Максимум ламп", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxthrusters", label = "Максимум трастеров", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxwheels", label = "Максимум колёс", type = "number", min = 0, max = 1000, category = "Лимиты" },
	{ cvar = "sbox_maxnpcs", label = "Максимум NPC", type = "number", min = 0, max = 1000, category = "Лимиты" },

	{ cvar = "sv_gravity", label = "Гравитация", type = "number", min = 0, max = 2000, category = "Физика" },
	{ cvar = "sv_friction", label = "Трение", type = "number", min = 0, max = 100, category = "Физика" },
	{ cvar = "sv_airaccelerate", label = "Ускорение в воздухе", type = "number", min = 0, max = 1000, category = "Физика" },
	{ cvar = "mp_falldamage", label = "Урон от падения", type = "bool", category = "Физика" },
}

-- --------------------------------------------------------------------
--  sh_util.lua — утилиты: очистка текста, форматирование времени, SteamID
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}
local C = AdminNeo.Config

function AdminNeo.CleanText(text, max)
	text = tostring(text or "")
	text = string.gsub(text, "[%c]", " ")
	text = string.gsub(text, "%s+", " ")
	text = string.Trim(text or "")
	if max and #text > max then
		text = string.sub(text, 1, max) .. "..."
	end
	return text
end

function AdminNeo.FormatDuration(seconds)
	seconds = tonumber(seconds) or 0
	if seconds <= 0 then return "навсегда" end

	local days = math.floor(seconds / 86400)
	local hours = math.floor((seconds % 86400) / 3600)
	local minutes = math.floor((seconds % 3600) / 60)

	if days > 0 then return string.format("%d д %d ч", days, hours) end
	if hours > 0 then return string.format("%d ч %d м", hours, minutes) end
	return string.format("%d м", math.max(minutes, 1))
end

function AdminNeo.FormatTime(stamp)
	stamp = tonumber(stamp) or os.time()
	return os.date("%d.%m.%Y %H:%M", stamp)
end

function AdminNeo.FormatShortTime(stamp)
	stamp = tonumber(stamp) or os.time()
	return os.date("%d.%m %H:%M:%S", stamp)
end

function AdminNeo.IsSteamID64(value)
	value = tostring(value or "")
	return #value >= 15 and string.match(value, "^%d+$") ~= nil
end

function AdminNeo.NormalizeSteamID(value)
	value = AdminNeo.CleanText(value, 64)
	if AdminNeo.IsSteamID64(value) then return value end
	if string.sub(value, 1, 5) == "STEAM" then
		local converted = util.SteamIDTo64(value)
		if converted and converted ~= "0" then return converted end
	end
	return nil
end

function AdminNeo.IsOwner(ply)
	if not IsValid(ply) then return false end

	if isfunction(ply.IsListenServerHost) then
		local ok, host = pcall(ply.IsListenServerHost, ply)
		if ok and host then return true end
	end

	local steamid64 = isfunction(ply.SteamID64) and ply:SteamID64() or nil
	local steamid = isfunction(ply.SteamID) and ply:SteamID() or nil

	for _, value in ipairs(AdminNeo.Config.OwnerSteamIDs or {}) do
		if value and (value == steamid64 or value == steamid) then
			return true
		end
	end

	return false
end

if SERVER then
	util.AddNetworkString("AdminNeo_Notify")

	function AdminNeo.NetCooldown(ply, key, seconds)
		if not IsValid(ply) then return false end

		local now = CurTime()
		ply.AdminNeo_NetStamps = ply.AdminNeo_NetStamps or {}

		local last = ply.AdminNeo_NetStamps[key] or 0
		if now - last < (seconds or 1) then return true end

		ply.AdminNeo_NetStamps[key] = now
		return false
	end

	function AdminNeo.NetNotify(ply, text, color, multiline)
		if not IsValid(ply) then return end

		net.Start("AdminNeo_Notify")
			net.WriteBit((multiline and true) or false)
			net.WriteString(tostring(text or ""))
			net.WriteColor(color or C.PrefixColor)
		net.Send(ply)
	end

	function AdminNeo.Notify(ply, text, color, multiline)
		if not IsValid(ply) then
			if not AdminNeo.SilentConsole then
				MsgN("[" .. C.Prefix .. "] " .. tostring(text or ""))
			end
			return
		end
		AdminNeo.NetNotify(ply, text, color, multiline)
	end

	function AdminNeo.BroadcastAdmins(text, color, permission)
		for _, ply in ipairs(player.GetAll()) do
			if IsValid(ply) and (not permission or AdminNeo.HasPermission(ply, permission)) then
				AdminNeo.NetNotify(ply, text, color)
			end
		end
	end
end
