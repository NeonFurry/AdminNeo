-- ======================================================================
--  AdminNeo — наказания (клиент)
--  Плашки бана/джейла и визуализация зон.
--
--  Разделы: cl_jail, cl_banpoint
-- ======================================================================

-- --------------------------------------------------------------------
--  cl_jail.lua — каркас джейл-зоны, плашка джейла
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local JailZone = nil
local JailInfo = nil

net.Receive("AdminNeo_JailZoneInfo", function()
	if net.ReadBool() then
		JailZone = {
			min = net.ReadVector(),
			max = net.ReadVector(),
		}
	else
		JailZone = nil
	end
end)

net.Receive("AdminNeo_JailInfo", function()
	if net.ReadBool() then
		JailInfo = {
			admin = net.ReadString(),
			steamid = net.ReadString(),
			group = net.ReadString(),
			expires = net.ReadUInt(32),
			reason = net.ReadString(),
		}
	else
		JailInfo = nil
	end
end)

function AdminNeo.FormatCountdown(seconds)
	seconds = math.max(0, math.floor(seconds or 0))

	local function plural(n, one, few, many)
		local m10 = n % 10
		local m100 = n % 100

		if m10 == 1 and m100 ~= 11 then return one end
		if m10 >= 2 and m10 <= 4 and (m100 < 12 or m100 > 14) then return few end

		return many
	end

	local days = math.floor(seconds / 86400)
	local hours = math.floor((seconds % 86400) / 3600)
	local minutes = math.floor((seconds % 3600) / 60)
	local secs = seconds % 60

	if days > 0 then
		local text = string.format("%d %s", days, plural(days, "день", "дня", "дней"))

		if hours > 0 then
			text = text .. string.format(" %d %s", hours, plural(hours, "час", "часа", "часов"))
		end

		return text
	end

	if hours > 0 then
		local text = string.format("%d %s", hours, plural(hours, "час", "часа", "часов"))

		if minutes > 0 then
			text = text .. string.format(" %d %s", minutes, plural(minutes, "минута", "минуты", "минут"))
		end

		return text
	end

	if minutes > 0 then
		local text = string.format("%d %s", minutes, plural(minutes, "минута", "минуты", "минут"))

		if secs > 0 then
			text = text .. string.format(" %d %s", secs, plural(secs, "секунда", "секунды", "секунд"))
		end

		return text
	end

	return string.format("%d %s", secs, plural(secs, "секунда", "секунды", "секунд"))
end

local function formatRemaining(seconds)
	return AdminNeo.FormatCountdown(seconds)
end

local function drawCageFrame(min, max, color, wireOnly)
	local center = (min + max) * 0.5
	local half = (max - min) * 0.5

	render.SetColorMaterial()

	local outer = Color(color.r, color.g, color.b, 235)
	local inner = Color(color.r, color.g, color.b, 80)
	local bar = Color(color.r, color.g, color.b, 130)
	local grid = Color(color.r, color.g, color.b, 120)

	render.DrawWireframeBox(center, Angle(0, 0, 0), -half, half, outer, false)
	render.DrawWireframeBox(center, Angle(0, 0, 0), -half + Vector(2, 2, 2), half - Vector(2, 2, 2), inner, false)

	local edgeColor = Color(color.r, color.g, color.b, 220)

	render.DrawLine(Vector(min.x, min.y, min.z), Vector(max.x, min.y, min.z), edgeColor)
	render.DrawLine(Vector(max.x, min.y, min.z), Vector(max.x, max.y, min.z), edgeColor)
	render.DrawLine(Vector(max.x, max.y, min.z), Vector(min.x, max.y, min.z), edgeColor)
	render.DrawLine(Vector(min.x, max.y, min.z), Vector(min.x, min.y, min.z), edgeColor)

	for _, corner in ipairs({ { min.x, min.y }, { max.x, min.y }, { max.x, max.y }, { min.x, max.y } }) do
		render.DrawLine(Vector(corner[1], corner[2], min.z), Vector(corner[1], corner[2], max.z), edgeColor)
	end

	for x = min.x, max.x, 48 do
		render.DrawLine(Vector(x, min.y, min.z), Vector(x, min.y, max.z), bar)
		render.DrawLine(Vector(x, max.y, min.z), Vector(x, max.y, max.z), bar)
	end

	for y = min.y, max.y, 48 do
		render.DrawLine(Vector(min.x, y, min.z), Vector(min.x, y, max.z), bar)
		render.DrawLine(Vector(max.x, y, min.z), Vector(max.x, y, max.z), bar)
	end

	for x = min.x, max.x, 64 do
		render.DrawLine(Vector(x, min.y, min.z), Vector(x, max.y, min.z), grid)
	end

	for y = min.y, max.y, 64 do
		render.DrawLine(Vector(min.x, y, min.z), Vector(max.x, y, min.z), grid)
	end
end

hook.Add("PostDrawTranslucentRenderables", "AdminNeo_JailCage", function(_, skybox)
	if skybox or not JailZone then return end

	drawCageFrame(JailZone.min, JailZone.max, Color(255, 150, 60, 235))
end)

function AdminNeo.HoloHUDActive()
	if not HOLOHUD2 then return false end

	if HOLOHUD2.IsEnabled and not HOLOHUD2.IsEnabled() then return false end
	if HOLOHUD2.IsVisible and not HOLOHUD2.IsVisible() then return false end
	if not HOLOHUD2.element or not HOLOHUD2.element.Get then return false end

	return HOLOHUD2.element.Get("adminneo_punish") ~= nil
end

function AdminNeo.DrawPunishmentPlate(title, accent, rows, footer, yOverride)
	local enabled = GetConVar("adminneo_plate_enable")
	local drawHud = GetConVar("cl_drawhud")

	if enabled and not enabled:GetBool() then return end
	if drawHud and not drawHud:GetBool() then return end
	local width = 520
	local height = 44 + #rows * 18 + (footer and 20 or 0)
	local x = ScrW() / 2 - width / 2
	local y = yOverride or 90

	local offsetCv = GetConVar("adminneo_plate_offset")

	if offsetCv then
		y = y + offsetCv:GetInt()
	end

	draw.RoundedBox(8, x, y, width, height, Color(12, 14, 20, 235))
	draw.RoundedBox(8, x, y, width, 3, accent)

	draw.SimpleText(title, "DermaDefaultBold", x + 16, y + 12, accent, 0, 0)

	for i, row in ipairs(rows) do
		draw.SimpleText(row[1] .. ": " .. tostring(row[2]), "DermaDefault", x + 16, y + 34 + (i - 1) * 18, Color(210, 216, 228), 0, 0)
	end

	if footer then
		draw.SimpleText(footer, "DermaDefault", x + width - 16, y + 34 + #rows * 18, Color(150, 158, 172), 2, 0)
	end
end

hook.Add("HUDPaint", "AdminNeo_JailHUD", function()
	if AdminNeo.HoloHUDActive() then return end
	if not JailInfo then return end

	local leftText = "бессрочно"

	if JailInfo.expires > 0 then
		leftText = AdminNeo.FormatCountdown(JailInfo.expires - os.time())
	end

	AdminNeo.DrawPunishmentPlate("ВЫ В ДЖАЙЛЕ", Color(255, 112, 122), {
		{ "Посадил", string.format("%s (%s)", JailInfo.admin, JailInfo.steamid) },
		{ "Группа", JailInfo.group ~= "" and JailInfo.group or "—" },
		{ "Осталось", leftText },
		{ "Причина", string.sub(tostring(JailInfo.reason or "не указана"), 1, 70) },
	}, "Оружие недоступно")
end)

function AdminNeo.GetJailPlateRows()
	if not JailInfo then return nil end

	local leftText = "бессрочно"

	if JailInfo.expires > 0 then
		leftText = AdminNeo.FormatCountdown(JailInfo.expires - os.time())
	end

	return {
		title = "ВЫ В ДЖЕЙЛЕ",
		accent = Color(255, 112, 122),
		rows = {
			{ "Посадил", string.format("%s (%s)", JailInfo.admin, JailInfo.steamid) },
			{ "Группа", JailInfo.group ~= "" and JailInfo.group or "—" },
			{ "Осталось", leftText },
			{ "Причина", string.sub(tostring(JailInfo.reason or "не указана"), 1, 70) },
		},
		footer = "Оружие недоступно",
	}
end

-- --------------------------------------------------------------------
--  cl_banpoint.lua — плашка бана, предпросмотр и оверлей зон
-- --------------------------------------------------------------------

CreateClientConVar("adminneo_plate_enable", "1", true, false, "Показывать плашки наказаний")
CreateClientConVar("adminneo_plate_offset", "0", true, false, "Сдвиг плашек наказаний по Y")

AdminNeo = AdminNeo or {}

local PlateInfo = nil

net.Receive("AdminNeo_BanInfo", function()
	local active = net.ReadBit() == 1
	local raw = net.ReadString()

	if not active then
		PlateInfo = nil
		return
	end

	local decoded = util.JSONToTable(raw or "")

	if istable(decoded) then
		PlateInfo = decoded
	end
end)

local Preview = nil

net.Receive("AdminNeo_BanPreview", function()
	Preview = {
		min = net.ReadVector(),
		max = net.ReadVector(),
		deadline = CurTime() + 15,
	}
end)

local function formatLeft(expires)
	if not expires or expires <= 0 then
		return "навсегда"
	end

	local left = expires - os.time()

	if left <= 0 then
		return "истёк"
	end

	if AdminNeo.FormatCountdown then
		return AdminNeo.FormatCountdown(left)
	end

	return string.format("%02d:%02d:%02d", math.floor(left / 3600), math.floor((left % 3600) / 60), left % 60)
end

hook.Add("HUDPaint", "AdminNeo_BanPlate", function()
	if AdminNeo.HoloHUDActive() then return end
	if not PlateInfo then return end

	local expires = tonumber(PlateInfo.expires) or 0
	local leftText = "навсегда"

	if expires > 0 then
		leftText = AdminNeo.FormatCountdown(expires - os.time())
	end

	AdminNeo.DrawPunishmentPlate("ВЫ ЗАБАНЕНЫ", Color(255, 112, 122), {
		{ "Админ", PlateInfo.admin or "?" },
		{ "Причина", PlateInfo.reason ~= "" and PlateInfo.reason or "не указана" },
		{ "Осталось", leftText },
		{ "SteamID", PlateInfo.steamid or "?" },
	})
end)

local function drawCageFrame(min, max, color, wireOnly)
	local center = (min + max) * 0.5
	local half = (max - min) * 0.5

	render.SetColorMaterial()

	local outer = Color(color.r, color.g, color.b, 235)
	local inner = Color(color.r, color.g, color.b, 80)
	local bar = Color(color.r, color.g, color.b, 130)
	local grid = Color(color.r, color.g, color.b, 120)

	render.DrawWireframeBox(center, Angle(0, 0, 0), -half, half, outer, false)
	render.DrawWireframeBox(center, Angle(0, 0, 0), -half + Vector(2, 2, 2), half - Vector(2, 2, 2), inner, false)

	local edgeColor = Color(color.r, color.g, color.b, 220)

	render.DrawLine(Vector(min.x, min.y, min.z), Vector(max.x, min.y, min.z), edgeColor)
	render.DrawLine(Vector(max.x, min.y, min.z), Vector(max.x, max.y, min.z), edgeColor)
	render.DrawLine(Vector(max.x, max.y, min.z), Vector(min.x, max.y, min.z), edgeColor)
	render.DrawLine(Vector(min.x, max.y, min.z), Vector(min.x, min.y, min.z), edgeColor)

	for _, corner in ipairs({ { min.x, min.y }, { max.x, min.y }, { max.x, max.y }, { min.x, max.y } }) do
		render.DrawLine(Vector(corner[1], corner[2], min.z), Vector(corner[1], corner[2], max.z), edgeColor)
	end

	for x = min.x, max.x, 48 do
		render.DrawLine(Vector(x, min.y, min.z), Vector(x, min.y, max.z), bar)
		render.DrawLine(Vector(x, max.y, min.z), Vector(x, max.y, max.z), bar)
	end

	for y = min.y, max.y, 48 do
		render.DrawLine(Vector(min.x, y, min.z), Vector(min.x, y, max.z), bar)
		render.DrawLine(Vector(max.x, y, min.z), Vector(max.x, y, max.z), bar)
	end

	for x = min.x, max.x, 64 do
		render.DrawLine(Vector(x, min.y, min.z), Vector(x, max.y, min.z), grid)
	end

	for y = min.y, max.y, 64 do
		render.DrawLine(Vector(min.x, y, min.z), Vector(max.x, y, min.z), grid)
	end
end

hook.Add("PostDrawTranslucentRenderables", "AdminNeo_BanCage", function(_, skybox)
	if skybox or not PlateInfo then return end

	local min, max

	if PlateInfo.min and PlateInfo.max then
		min = Vector(PlateInfo.min[1], PlateInfo.min[2], PlateInfo.min[3])
		max = Vector(PlateInfo.max[1], PlateInfo.max[2], PlateInfo.max[3])
	elseif PlateInfo.pos then
		local center = Vector(PlateInfo.pos[1], PlateInfo.pos[2], PlateInfo.pos[3])
		min = center - Vector(140, 140, 0)
		max = center + Vector(140, 140, 220)
	else
		return
	end

	drawCageFrame(min, max, Color(255, 80, 90, 235))
end)
hook.Add("PostDrawTranslucentRenderables", "AdminNeo_BanPreviewDraw", function(_, skybox)
	if skybox or not Preview then return end
	if CurTime() > Preview.deadline then
		Preview = nil
		return
	end

	drawCageFrame(Preview.min, Preview.max, Color(255, 210, 80, 235))
end)
local ShownJail = nil
local ShownBan = nil

net.Receive("AdminNeo_ZoneShow", function()
	if net.ReadBool() then
		ShownJail = { min = net.ReadVector(), max = net.ReadVector() }
	else
		ShownJail = nil
	end

	if net.ReadBool() then
		ShownBan = { min = net.ReadVector(), max = net.ReadVector() }
	else
		ShownBan = nil
	end
end)

hook.Add("PostDrawTranslucentRenderables", "AdminNeo_ZoneShowDraw", function(_, skybox)
	if skybox then return end

	if ShownJail then
		drawCageFrame(ShownJail.min, ShownJail.max, Color(255, 150, 60, 90), true)
	end

	if ShownBan then
		drawCageFrame(ShownBan.min, ShownBan.max, Color(255, 80, 90, 90), true)
	end
end)
local function requestStatus()
	net.Start("AdminNeo_StatusSync")
	net.SendToServer()
end

timer.Create("AdminNeo_StatusSync", 10, 0, requestStatus)

timer.Simple(1, requestStatus)
timer.Simple(3, requestStatus)

hook.Add("PlayerSpawn", "AdminNeo_StatusSyncSpawn", function()
	timer.Simple(1, requestStatus)
end)

hook.Add("InitPostEntity", "AdminNeo_StatusSyncInit", function()
	timer.Simple(1, requestStatus)
end)

function AdminNeo.GetBanPlateRows()
	if not PlateInfo then return nil end

	local expires = tonumber(PlateInfo.expires) or 0
	local leftText = "навсегда"

	if expires > 0 then
		leftText = AdminNeo.FormatCountdown(expires - os.time())
	end

	return {
		title = "ВЫ ЗАБАНЕНЫ",
		accent = Color(255, 112, 122),
		rows = {
			{ "Админ", PlateInfo.admin or "?" },
			{ "Причина", PlateInfo.reason ~= "" and PlateInfo.reason or "не указана" },
			{ "Осталось", leftText },
			{ "SteamID", PlateInfo.steamid or "?" },
		},
	}
end
