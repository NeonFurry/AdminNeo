AdminNeo = AdminNeo or {}

local COL = {
	bg = Color(12, 14, 20),
	header = Color(18, 21, 28),
	sidebar = Color(15, 18, 24),
	card = Color(31, 36, 47),
	cardHover = Color(43, 51, 67),
	line = Color(44, 51, 65),
	text = Color(232, 238, 246),
	dim = Color(148, 158, 175),
	accent = Color(96, 190, 255),
	ok = Color(110, 222, 150),
	bad = Color(255, 112, 122),
}

local ClientSettings = { width = 1120, height = 720 }

local function loadClientSettings()
	local raw = file.Read("adminneo_client.json", "DATA")
	if not raw or raw == "" then return end

	local data = util.JSONToTable(raw)
	if not istable(data) then return end

	ClientSettings.width = math.Clamp(tonumber(data.width) or 1120, 760, 3840)
	ClientSettings.height = math.Clamp(tonumber(data.height) or 720, 620, 2160)
	ClientSettings.x = tonumber(data.x)
	ClientSettings.y = tonumber(data.y)
	ClientSettings.openKey = tonumber(data.openKey) or 0
end

local function saveClientSettings()
	file.Write("adminneo_client.json", util.TableToJSON(ClientSettings, true))
end

loadClientSettings()

local Data = { players = {}, groups = {}, bans = {}, logs = {}, teams = {}, teamDefaults = {}, teamKeys = {}, allPerms = {}, permCatalog = {}, serverSettings = {}, motd = {}, cleanup = {}, prefs = {}, loadouts = {}, loadoutReplace = true, adminBase = {}, jailed = {}, me = { perms = {} } }

local SelectedSteamID = nil
local SelectedGroup = nil
local SelectedBan = nil
local SelectedTeam = nil
local SearchText = ""
local LogFilter = ""
local BanFilter = ""
local LogKind = "all"
local CurrentTab = "players"
local Frame = nil
local StatusLabel = nil
local Refs = {}
local Nav = {}
local Tabs = {}
local Editing = { group = nil, title = "", level = 0, color = { 200, 200, 200 }, inherits = "", team = "", perms = {}, dirty = false }
local TeamEditing = { team = nil, name = "", color = { 220, 220, 220 }, groups = {}, values = {} }
local PendingSelect = nil
local PendingTeam = nil
local ActionView = "root"
local SelectedLoadoutGroup = nil
local LoadoutEditing = {}
local LoadoutOrder = {}
local queueAutosave
local LoadoutPrimary = nil
local LoadoutFilter = ""
local LoadoutOnlySelected = false
local LoadoutCategoryFilter = "all"
local LoadoutReplaceUpdating = false

local hasPerm
local setStatus
local sendAction
local runAction
local refreshPlayers
local refreshGroups
local refreshLogs
local refreshBans
local refreshTeams
local refreshSettings
local refreshMotd
local refreshCleanup
local refreshUser
local refreshLoadout
local refreshAdminBase
local refreshJail
local refreshCard
local refreshAll
local rebuildGroupEditor
local rebuildTeamEditor
local updateGroupHeader

hasPerm = function(permission, minLevel)
	if not permission or permission == "" then return true end
	if Data.me and Data.me.owner then return true end
	if Data.me and Data.me.wildcard then return true end
	if Data.me and Data.me.perms and Data.me.perms[permission] then return true end
	if minLevel and Data.me and (Data.me.level or 0) >= minLevel then return true end
	return false
end

setStatus = function(text, color)
	if not IsValid(StatusLabel) then return end
	StatusLabel:SetText(text or "")
	StatusLabel:SetTextColor(color or COL.dim)
end

sendAction = function(command, target, extra)
	net.Start("AdminNeo_MenuAction")
		net.WriteString(command or "")
		net.WriteString(target or "")
		net.WriteString(extra or "")
	net.SendToServer()
end
local function requestMenuData(delay)
	local function send()
		net.Start("AdminNeo_MenuRequest")
		net.SendToServer()
	end

	if delay and delay > 0 then
		timer.Simple(delay, send)
	else
		send()
	end
end


local function selectedPlayer()
	if not SelectedSteamID then return nil end

	for _, entry in ipairs(Data.players or {}) do
		if entry.steamid == SelectedSteamID then return entry end
	end

	return nil
end

local function toSteamID(steamid)
	steamid = tostring(steamid or "")

	if steamid == "" then return steamid end
	if string.match(steamid, "^STEAM_%d:%d:%d+$") then return steamid end

	if string.match(steamid, "^%d+$") and #steamid == 17 and util.SteamIDFrom64 then
		local ok, converted = pcall(util.SteamIDFrom64, steamid)

		if ok and isstring(converted) and converted ~= "" then
			return converted
		end
	end

	return steamid
end

local function copySteamID(entry)
	if not entry or not entry.steamid then
		setStatus("Игрок не выбран", COL.bad)
		return
	end

	local id = toSteamID(entry.steamid)

	if id == "" then
		setStatus("У игрока нет SteamID", COL.bad)
		return
	end

	if SetClipboardText then
		local ok = pcall(SetClipboardText, id)

		if not ok then
			MsgN("[AdminNeo] Не удалось записать в буфер: " .. tostring(id))
		end
	else
		MsgN("[AdminNeo] SetClipboardText недоступен, SteamID: " .. tostring(id))
	end

	chat.AddText(Color(110, 222, 150), "[AdminNeo] ", Color(232, 238, 246), "SteamID скопирован: " .. id)
	setStatus("SteamID скопирован: " .. id, COL.ok)
end

local function avatar(parent, steamid, size)
	local image = vgui.Create("AvatarImage", parent)
	image:SetSize(size, size)
	image:SetMouseInputEnabled(false)

	if steamid then
		pcall(function() image:SetSteamID(steamid, size) end)
	end

	return image
end

local function makeChip(parent)
	local panel = vgui.Create("DPanel", parent)
	panel.Text = ""
	panel.Col = Color(200, 200, 200)
	panel:SetSize(24, 20)
	panel:SetMouseInputEnabled(false)
	panel.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(self.Col.r, self.Col.g, self.Col.b, 40))
		draw.SimpleText(self.Text, "DermaDefaultBold", w / 2, h / 2, self.Col, 1, 1)
	end
	return panel
end

local function setChip(panel, text, color)
	panel.Text = text or ""
	panel.Col = color or COL.dim

	surface.SetFont("DermaDefaultBold")
	local width = surface.GetTextSize(panel.Text)
	panel:SetSize(width + 18, 20)
end

local function openInputDialog(title, inputs, onSubmit)
	local dialog = vgui.Create("DFrame")
	dialog:SetSize(380, 96 + #inputs * 52)
	dialog:Center()
	dialog:SetTitle(title)
	dialog:MakePopup()

	local y = 42
	local entries = {}

	for _, input in ipairs(inputs) do
		local label = vgui.Create("DLabel", dialog)
		label:SetPos(15, y)
		label:SetText(input.label or "")
		label:SizeToContents()

		local entry = vgui.Create("DTextEntry", dialog)
		entry:SetPos(15, y + 18)
		entry:SetSize(350, 24)
		entry:SetText(input.default or "")
		entries[#entries + 1] = entry

		y = y + 52
	end

	local apply = vgui.Create("DButton", dialog)
	apply:SetPos(15, y)
	apply:SetSize(170, 28)
	apply:SetText("Применить")
	apply.DoClick = function()
		local values = {}

		for i = 1, #entries do
			values[i] = AdminNeo.CleanText(entries[i]:GetValue(), 120)
		end

		dialog:Close()
		onSubmit(values)
	end

	local cancel = vgui.Create("DButton", dialog)
	cancel:SetPos(195, y)
	cancel:SetSize(170, 28)
	cancel:SetText("Отмена")
	cancel.DoClick = function() dialog:Close() end
end

local function openGroupDialog(onSubmit)
	local dialog = vgui.Create("DFrame")
	dialog:SetSize(380, 226)
	dialog:Center()
	dialog:SetTitle("Выдать группу")
	dialog:MakePopup()

	local combo = vgui.Create("DComboBox", dialog)
	combo:SetPos(15, 40)
	combo:SetSize(350, 28)

	for _, group in ipairs(Data.groups or {}) do
		combo:AddChoice(group.name, group.name)
	end

	local minutes = vgui.Create("DTextEntry", dialog)
	minutes:SetPos(15, 96)
	minutes:SetSize(350, 24)
	minutes:SetText("0")
	minutes:SetPlaceholderText("Минуты (0 = навсегда)")

	local apply = vgui.Create("DButton", dialog)
	apply:SetPos(15, 136)
	apply:SetSize(170, 28)
	apply:SetText("Применить")
	apply.DoClick = function()
		local groupName = combo:GetValue()

		if not groupName or groupName == "" then
			setStatus("Сначала выберите группу в списке", COL.bad)
			return
		end

		dialog:Close()
		onSubmit(groupName, math.max(0, math.floor(tonumber(minutes:GetValue()) or 0)))
	end

	local cancel = vgui.Create("DButton", dialog)
	cancel:SetPos(195, 136)
	cancel:SetSize(170, 28)
	cancel:SetText("Отмена")
	cancel.DoClick = function() dialog:Close() end
end

local function openAccessEditor(entry)
	local dialog = vgui.Create("DFrame")
	dialog:SetSize(460, 340)
	dialog:Center()
	dialog:SetTitle("Права игрока: " .. entry.name)
	dialog:MakePopup()

	local hint = vgui.Create("DLabel", dialog)
	hint:SetPos(15, 34)
	hint:SetSize(430, 34)
	hint:SetWrap(true)
	hint:SetText("Права через пробел или запятую: kick, ban, * . Запрет перекрывает права группы.")
	hint:SetTextColor(COL.dim)

	local allowLabel = vgui.Create("DLabel", dialog)
	allowLabel:SetPos(15, 74)
	allowLabel:SetSize(200, 18)
	allowLabel:SetText("Разрешено")
	allowLabel:SetTextColor(COL.ok)

	local allowEntry = vgui.Create("DTextEntry", dialog)
	allowEntry:SetPos(15, 92)
	allowEntry:SetSize(430, 56)
	allowEntry:SetMultiline(true)
	allowEntry:SetText(table.concat(entry.allow or {}, " "))

	local denyLabel = vgui.Create("DLabel", dialog)
	denyLabel:SetPos(15, 156)
	denyLabel:SetSize(200, 18)
	denyLabel:SetText("Запрещено")
	denyLabel:SetTextColor(COL.bad)

	local denyEntry = vgui.Create("DTextEntry", dialog)
	denyEntry:SetPos(15, 174)
	denyEntry:SetSize(430, 56)
	denyEntry:SetMultiline(true)
	denyEntry:SetText(table.concat(entry.deny or {}, " "))

	local function collect(text)
		local list = {}

		for token in string.gmatch(text or "", "[^%s,]+") do
			list[#list + 1] = token
		end

		return list
	end

	local apply = vgui.Create("DButton", dialog)
	apply:SetPos(15, 244)
	apply:SetSize(205, 28)
	apply:SetText("Применить")
	apply.DoClick = function()
		net.Start("AdminNeo_UserAccess")
			net.WriteString(util.TableToJSON({
				steamid = entry.steamid,
				allow = collect(allowEntry:GetValue()),
				deny = collect(denyEntry:GetValue()),
			}))
		net.SendToServer()

		dialog:Close()
		setStatus("Сохранение прав " .. entry.name .. "...")
	end

	local reset = vgui.Create("DButton", dialog)
	reset:SetPos(230, 244)
	reset:SetSize(100, 28)
	reset:SetText("Очистить")
	reset.DoClick = function()
		allowEntry:SetText("")
		denyEntry:SetText("")
	end

	local cancel = vgui.Create("DButton", dialog)
	cancel:SetPos(340, 244)
	cancel:SetSize(105, 28)
	cancel:SetText("Отмена")
	cancel.DoClick = function() dialog:Close() end
end

runAction = function(action)
	if not hasPerm(action.perm, action.minLevel) then
		setStatus("Нет права: " .. tostring(action.perm), COL.bad)
		return
	end

	local selected = selectedPlayer()
	if not selected then
		setStatus("Сначала выберите игрока слева", COL.bad)
		return
	end

	if not selected.canTarget and not selected.isSelf then
		setStatus("Нельзя: у цели равный или более высокий уровень", COL.bad)
		return
	end

	local target = "#" .. selected.steamid

	if action.accessDialog then
		openAccessEditor(selected)
		return
	end

	if action.groupDialog then
		openGroupDialog(function(groupName, minutes)
			sendAction(action.cmd, target, groupName .. (minutes > 0 and (" " .. minutes) or ""))
		end)
		return
	end

	if action.inputs then
		openInputDialog(action.label, action.inputs, function(values)
			sendAction(action.cmd, target, table.concat(values, " "))
		end)
		return
	end

	sendAction(action.cmd, target, "")
end

local SERVER_ACTIONS = {
	{ cmd = "reload", label = "Перечитать конфиг", perm = "reload", hint = "Заново читает groups.txt, привязки и баны." },
	{ cmd = "banpos", label = "Точка бана (на вашей позиции)", perm = "banpos", hint = "Только суперадмин; задаёт центр бан-зоны." },
	{ cmd = "jailpos", label = "Точка тюрьмы (на вашей позиции)", perm = "jail", hint = "Ставит зону тюрьмы в текущей точке." },
	{ cmd = "cleanup", label = "Очистить карту", perm = "cleanup", confirm = "Удалить все объекты игроков на карте?", hint = "Удаляет все объекты, принадлежащие игрокам." },
}

local function runServerAction(action)
	if not hasPerm(action.perm) then
		setStatus("Нет права: " .. tostring(action.perm), COL.bad)
		return
	end

	if action.confirm then
		Derma_Query(action.confirm, "Подтверждение", "Да", function()
			sendAction(action.cmd, "", "yes")
		end, "Отмена", function() end)
		return
	end

	sendAction(action.cmd, "", "")
end

local SECTIONS = {
	{
		title = "Наказания",
		actions = {
			{ cmd = "slay", label = "Убить", perm = "slay" },
			{ cmd = "kick", label = "Кикнуть", perm = "kick", inputs = { { label = "Причина", default = "" } } },
			{ cmd = "ban", label = "Забанить", perm = "ban", hint = "Время: 10s, 5m, 1h, 1d", inputs = { { label = "Время (10s/5m/1h, 0 = навсегда)", default = "1h" }, { label = "Причина", default = "" } } },
			{ cmd = "banid", label = "Бан по SteamID", perm = "ban", hint = "Можно банить офлайн", inputs = { { label = "SteamID", default = "" }, { label = "Время (10s/5m/1h)", default = "1h" }, { label = "Причина", default = "" } } },
			{ cmd = "unban", label = "Снять бан", perm = "unban", hint = "По SteamID или нику", inputs = { { label = "SteamID или ник", default = "" }, { label = "Причина", default = "" } } },
			{ cmd = "mute", label = "Мут голоса", perm = "mute" },
			{ cmd = "unmute", label = "Размут", perm = "mute" },
			{ cmd = "gag", label = "Гаг чата", perm = "gag" },
			{ cmd = "ungag", label = "Разгаг", perm = "gag" },
			{ cmd = "jail", label = "Посадить в тюрьму", perm = "jail", minLevel = 50, hint = "Клетка, причина в плашке", inputs = { { label = "Время (10s/5m/1h, 0 = бессрочно)", default = "10m" }, { label = "Причина", default = "" } } },
			{ cmd = "unjail", label = "Выпустить", perm = "jail", minLevel = 50 },
			{ cmd = "blind", label = "Ослепить", perm = "blind", minLevel = 50, inputs = { { label = "Секунды", default = "10" } } },
			{ cmd = "unblind", label = "Вернуть зрение", perm = "blind", minLevel = 50 },
			{ cmd = "cloak", label = "Невидимость", perm = "cloak", minLevel = 70 },
			{ cmd = "uncloak", label = "Снять невидимость", perm = "cloak", minLevel = 70 },
			{ cmd = "slap", label = "Шлёпнуть", perm = "slap", minLevel = 50, inputs = { { label = "Урон", default = "10" } } },
		},
	},
	{
		title = "Состояние",
		actions = {
			{ cmd = "freeze", label = "Заморозить", perm = "freeze" },
			{ cmd = "unfreeze", label = "Разморозить", perm = "freeze" },
			{ cmd = "god", label = "Бессмертие вкл", perm = "god" },
			{ cmd = "ungod", label = "Бессмертие выкл", perm = "god" },
			{ cmd = "hp", label = "Здоровье", perm = "hp", inputs = { { label = "HP (1-1000)", default = "100" } } },
			{ cmd = "armor", label = "Броня", perm = "armor", inputs = { { label = "Броня (0-255)", default = "100" } } },
			{ cmd = "respawn", label = "Возродить", perm = "respawn" },
			{ cmd = "speed", label = "Скорость", perm = "speed", minLevel = 50, inputs = { { label = "Множитель (0.1-5)", default = "1" } } },
		},
	},
	{
		title = "Перемещение",
		actions = {
			{ cmd = "tp", label = "К игроку", perm = "tp" },
			{ cmd = "bring", label = "Притянуть", perm = "bring" },
			{ cmd = "return", label = "Вернуть", perm = "return" },
			{ cmd = "noclip", label = "Noclip", perm = "noclip" },
			{ cmd = "send", label = "Отправить к...", perm = "send", minLevel = 50, inputs = { { label = "Ник второго игрока", default = "" } } },
			{ cmd = "jailtp", label = "Телепорт в тюрьму", perm = "jail", minLevel = 50 },
		},
	},
	{
		title = "Инвентарь и мир",
		actions = {
			{ cmd = "strip", label = "Забрать оружие", perm = "strip" },
			{ cmd = "give", label = "Выдать оружие", perm = "give", inputs = { { label = "Класс оружия", default = "weapon_crowbar" } } },
			{ cmd = "ignite", label = "Поджечь", perm = "ignite", inputs = { { label = "Секунды", default = "10" } } },
			{ cmd = "extinguish", label = "Потушить", perm = "ignite" },
			{ cmd = "clean", label = "Убрать объекты", perm = "clean" },
		},
	},
	{
		title = "Права",
		actions = {
			{ cmd = "setgroup", label = "Выдать группу", perm = "setgroup", groupDialog = true },
			{ cmd = "removeuser", label = "Снять группу", perm = "setgroup" },
			{ cmd = "useraccess", label = "Права игрока", perm = "userallow", minLevel = 90, accessDialog = true },
		},
	},
}

local function actionButton(parent, action, width, height)
	local button = vgui.Create("DButton", parent)
	button:SetSize(width, height)
	button:SetText(action.label)
	button:SetFont("DermaDefault")

	if action.hint then
		pcall(function() button:SetTooltip(action.hint) end)
	end
	button:SetTextColor(COL.text)
	button.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)

		if not hasPerm(action.perm, action.minLevel) then
			draw.RoundedBox(4, 0, 0, w, h, Color(8, 10, 14, 130))
		end
	end
	button.DoClick = function()
		if not hasPerm(action.perm, action.minLevel) then
			setStatus("Нет права: " .. tostring(action.perm), COL.bad)
			return
		end
		runAction(action)
	end

	return button
end

local function findAction(command)
	for _, section in ipairs(SECTIONS) do
		for _, action in ipairs(section.actions) do
			if action.cmd == command then return action end
		end
	end

	return nil
end

local function openPlayerHistory(entry)
	if not entry then return end

	local history = vgui.Create("DFrame")
	history:SetSize(780, 520)
	history:Center()
	history:SetTitle("История: " .. tostring(entry.name or entry.steamid))
	history:MakePopup()

	local info = vgui.Create("DLabel", history)
	info:Dock(TOP)
	info:SetTall(24)
	info:SetFont("DermaDefault")
	info:SetTextColor(COL.dim)

	local list = vgui.Create("DListView", history)
	list:Dock(FILL)
	list:AddColumn("Время"):SetWidth(110)
	list:AddColumn("Тип"):SetWidth(80)
	list:AddColumn("Кто"):SetWidth(140)
	list:AddColumn("Действие"):SetWidth(150)
	list:AddColumn("Детали")

	local needle = string.lower(tostring(entry.steamid or ""))
	local logs = 0
	local bans = 0

	for _, record in ipairs(Data.logs or {}) do
		local target = string.lower(tostring(record.target or ""))
		local details = string.lower(tostring(record.details or ""))

		if needle ~= "" and (target == needle or string.find(details, needle, 1, true)) then
			logs = logs + 1

			list:AddLine(
				os.date("%d.%m %H:%M:%S", tonumber(record.time) or 0),
				record.kind == "player" and "игрок" or "админ",
				record.actor or "",
				record.action or "",
				record.details or ""
			)
		end
	end

	for _, ban in ipairs(Data.bans or {}) do
		if needle ~= "" and tostring(ban.steamid or "") == entry.steamid then
			bans = bans + 1

			list:AddLine(
				"—",
				"бан",
				"—",
				ban.reason ~= "" and ban.reason or "—",
				ban.expires > 0 and ("до " .. os.date("%d.%m.%Y %H:%M", ban.expires)) or "навсегда"
			)
		end
	end

	info:SetText(string.format("Записей журнала: %d, банов: %d", logs, bans))
end

local function openPlayerMenu(entry)
	local menu = DermaMenu()

	menu:AddOption("Скопировать SteamID (STEAM_0)", function()
		SelectedSteamID = entry.steamid
		copySteamID(entry)
	end)

	for _, command in ipairs({ "kick", "ban", "slay", "freeze", "tp", "bring", "setgroup" }) do
		local action = findAction(command)

		if action and hasPerm(action.perm, action.minLevel) then
			menu:AddOption(action.label, function()
				SelectedSteamID = entry.steamid
				refreshCard()
				runAction(action)
			end)
		end
	end

	if entry.steamid then
		menu:AddOption("История игрока", function()
			openPlayerHistory(entry)
		end)
	end

	menu:Open()
end

local function createPlayerRow(parent, entry)
	local row = vgui.Create("DButton", parent)
	row:SetText("")
	row.Entry = entry
	row.Paint = function(self, w, h)
		local selected = SelectedSteamID == entry.steamid
		local background = selected and Color(46, 58, 76) or (self:IsHovered() and COL.cardHover or COL.card)

		draw.RoundedBox(6, 0, 0, w, h, background)

		if selected then
			surface.SetDrawColor(COL.accent)
			surface.DrawRect(0, 8, 3, h - 16)
		end
	end
	row.DoClick = function()
		SelectedSteamID = entry.steamid
		refreshCard()
	end
	row.DoRightClick = function()
		SelectedSteamID = entry.steamid
		refreshCard()
		openPlayerMenu(entry)
	end

	local image = avatar(row, entry.steamid, 32)
	image:SetPos(8, 6)

	local name = vgui.Create("DLabel", row)
	name:SetPos(50, 4)
	name:SetSize(260, 18)
	name:SetFont("DermaDefaultBold")
	name:SetText(entry.name)
	name:SetTextColor(COL.text)
	name:SetMouseInputEnabled(false)

	local group = vgui.Create("DLabel", row)
	group:SetPos(50, 22)
	group:SetSize(260, 16)
	group:SetFont("DermaDefault")
	group:SetText(entry.team and entry.team ~= "" and (entry.group .. "  ·  " .. entry.team) or entry.group)
	group:SetTextColor(Color(entry.color[1], entry.color[2], entry.color[3]))
	group:SetMouseInputEnabled(false)

	local ping = vgui.Create("DLabel", row)
	ping:SetWide(44)
	ping:SetFont("DermaDefault")
	ping:SetText(tostring(entry.ping))
	ping:SetTextColor(COL.dim)
	ping:SetContentAlignment(6)
	ping:SetMouseInputEnabled(false)
	ping:Dock(RIGHT)
	ping:DockMargin(0, 0, 10, 0)

	return row
end

refreshPlayers = function()
	local scroll = Refs.playerScroll
	if not IsValid(scroll) then return end

	local canvas = scroll:GetCanvas()
	canvas:Clear()

	local list = {}

	for _, entry in ipairs(Data.players or {}) do
		local haystack = string.lower(entry.name .. " " .. entry.group .. " " .. entry.groupName)

		if SearchText == "" or string.find(haystack, SearchText, 1, true) then
			list[#list + 1] = entry
		end
	end

	table.sort(list, function(a, b)
		if a.level ~= b.level then return a.level > b.level end
		return string.lower(a.name) < string.lower(b.name)
	end)

	local y = 0
	local width = scroll:GetWide() - 18

	for _, entry in ipairs(list) do
		local row = createPlayerRow(canvas, entry)
		row:SetPos(4, y)
		row:SetSize(width, 44)
		row:InvalidateLayout(true)

		y = y + 48
	end

	canvas:SetSize(width, math.max(y, scroll:GetTall()))
end

refreshCard = function()
	if not IsValid(Refs.cardName) then return end

	local entry = selectedPlayer()

	if not entry then
		Refs.cardName:SetText("Игрок не выбран")
		Refs.cardInfo:SetText("Кликните по игроку слева. ПКМ — быстрые действия.")
		setChip(Refs.cardChip, "—", COL.dim)
		pcall(function() Refs.cardAvatar:SetPlayer(NULL, 64) end)

		return
	end

	Refs.cardName:SetText(entry.name)
	setChip(Refs.cardChip, entry.group, Color(entry.color[1], entry.color[2], entry.color[3]))

	local info = string.format("%s  |  %s  |  пинг %d  |  %s",
		entry.steamid,
		(entry.team and entry.team ~= "") and entry.team or "без команды",
		entry.ping,
		entry.alive and "жив" or "мёртв"
	)

	local allowCount = #(entry.allow or {})
	local denyCount = #(entry.deny or {})
	if allowCount > 0 or denyCount > 0 then
		info = info .. string.format("  |  +%d / -%d", allowCount, denyCount)
	end

	Refs.cardInfo:SetText(info)
	pcall(function() Refs.cardAvatar:SetSteamID(entry.steamid, 64) end)
end

updateGroupHeader = function(group)
	if IsValid(Refs.groupName) then
		Refs.groupName:SetText(string.format("код: %s%s", group.name,
			group.inherits ~= "" and ("  |  наследует: " .. group.inherits) or ""
		))
	end

	if IsValid(Refs.groupHint) then
		local hint = string.format("уровень %d  |  прав %d", group.level, group.count)

		if (group.denies or 0) > 0 then
			hint = hint .. string.format("  |  запретов %d", group.denies)
		end

		Refs.groupHint:SetText(hint)
	end
end

rebuildGroupEditor = function()
	if not IsValid(Refs.groupEditor) or not IsValid(Refs.permScroll) then return end

	local group = nil
	for _, entry in ipairs(Data.groups or {}) do
		if entry.name == SelectedGroup then
			group = entry
			break
		end
	end

	if not group then
		if IsValid(Refs.groupTitleEntry) then
			Refs.groupTitleEntry:SetText("")
			Refs.groupTitleEntry:SetEnabled(false)
		end
		if IsValid(Refs.groupName) then Refs.groupName:SetText("Группа не выбрана") end
		if IsValid(Refs.groupHint) then Refs.groupHint:SetText("") end
		if IsValid(Refs.levelEntry) then
			Refs.levelEntry:SetText("0")
			Refs.levelEntry:SetEnabled(false)
		end
		if IsValid(Refs.colorButton) then Refs.colorButton:SetEnabled(false) end
		if IsValid(Refs.inheritsCombo) then Refs.inheritsCombo:SetEnabled(false) end
		if IsValid(Refs.teamCombo) then
			Refs.teamCombo:Clear()
			Refs.teamCombo:SetEnabled(false)
		end
		if IsValid(Refs.saveGroup) then Refs.saveGroup:SetEnabled(false) end
		if IsValid(Refs.deleteGroup) then Refs.deleteGroup:SetEnabled(false) end
		Refs.permScroll:GetCanvas():Clear()
		return
	end

	if Editing.group ~= group.name then
		Editing.group = group.name
		Editing.title = group.title
		Editing.level = group.level
		Editing.inherits = group.inherits or ""
		Editing.team = group.team or ""
		Editing.color = { group.color[1], group.color[2], group.color[3] }
		Editing.perms = {}

		for perm in pairs(group.own or {}) do
			Editing.perms[perm] = true
		end
	end

	local readonly = ((Data.me.level or 0) <= group.level and not Data.me.owner) or not hasPerm("groups")

	updateGroupHeader(group)

	if IsValid(Refs.groupTitleEntry) then
		Refs.groupTitleEntry:SetText(Editing.title)
		Refs.groupTitleEntry:SetEnabled(not readonly)
	end

	if IsValid(Refs.colorButton) then
		Refs.colorButton.Col = Color(Editing.color[1], Editing.color[2], Editing.color[3])
		Refs.colorButton:SetEnabled(not readonly)
	end

	if IsValid(Refs.levelEntry) then
		Refs.levelEntry:SetText(tostring(Editing.level))
		Refs.levelEntry:SetEnabled(not readonly)
	end

	if IsValid(Refs.inheritsCombo) then
		local combo = Refs.inheritsCombo
		combo:Clear()
		combo:AddChoice("— не наследует", "")

		local selectedIndex = 1
		local index = 1

		for _, entry in ipairs(Data.groups or {}) do
			if entry.name ~= group.name then
				index = index + 1
				combo:AddChoice(entry.name .. " (" .. entry.title .. ")", entry.name)

				if entry.name == Editing.inherits then
					selectedIndex = index
				end
			end
		end

		combo:ChooseOptionID(selectedIndex)
		combo:SetEnabled(not readonly)
	end

	if IsValid(Refs.teamCombo) then
		local combo = Refs.teamCombo
		combo:Clear()
		combo:AddChoice("— без команды", "")

		local selectedIndex = 1
		local index = 1

		for _, team in ipairs(Data.teams or {}) do
			index = index + 1
			combo:AddChoice(team.name, team.name)

			if team.name == Editing.team then
				selectedIndex = index
			end
		end

		combo:ChooseOptionID(selectedIndex)
		combo:SetEnabled(not readonly)
	end

	if IsValid(Refs.saveGroup) then
		Refs.saveGroup:SetEnabled(not readonly)
	end

	if IsValid(Refs.deleteGroup) then
		Refs.deleteGroup:SetEnabled(not readonly and group.name ~= AdminNeo.Config.DefaultGroup)
	end

	local scroll = Refs.permScroll
	local canvas = scroll:GetCanvas()
	canvas:Clear()

	local y = 0
	local width = scroll:GetWide() - 16

	local catalog = istable(Data.permCatalog) and #Data.permCatalog > 0 and Data.permCatalog or nil

	if not catalog then
		catalog = {}

		for _, perm in ipairs(Data.allPerms or {}) do
			catalog[#catalog + 1] = { name = perm, desc = "", category = "Прочее" }
		end
	end

	local categories = {}
	local order = {}

	for _, entry in ipairs(catalog) do
		local category = entry.category or "Прочее"

		if not categories[category] then
			categories[category] = {}
			order[#order + 1] = category
		end

		categories[category][#categories[category] + 1] = entry
	end

	local wildcardRow = vgui.Create("DPanel", canvas)
	wildcardRow:SetPos(0, y)
	wildcardRow:SetSize(width, 26)
	wildcardRow.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(32, 38, 48, 160))
	end
	wildcardRow:SetPaintBackground(false)

	local wildcardBox = vgui.Create("DCheckBox", wildcardRow)
	wildcardBox:SetPos(8, 5)
	wildcardBox:SetValue(Editing.perms["*"] == true)
	wildcardBox:SetEnabled(not readonly)
	wildcardBox.OnChange = function(_, value)
		Editing.perms["*"] = value and true or nil
		Editing.dirty = true
	end

	local wildcardLabel = vgui.Create("DLabel", wildcardRow)
	wildcardLabel:SetPos(34, 5)
	wildcardLabel:SetSize(width - 50, 18)
	wildcardLabel:SetFont("DermaDefaultBold")
	wildcardLabel:SetText("Все права (*) — как у владельца")
	wildcardLabel:SetTextColor(COL.ok)
	wildcardLabel:SetMouseInputEnabled(false)

	y = y + 32
	for _, category in ipairs(order) do
		local entries = categories[category]
		local header = vgui.Create("DLabel", canvas)
		header:SetPos(2, y + 4)
		header:SetSize(width, 18)
		header:SetFont("DermaDefaultBold")
		header:SetText(string.format("%s (%d)", category, #entries))
		header:SetTextColor(COL.accent)
		header:SetMouseInputEnabled(false)

		y = y + 24

		for _, entry in ipairs(entries) do
			local perm = entry.name

			local row = vgui.Create("DPanel", canvas)
			row:SetPos(8, y)
			row:SetSize(width - 8, 22)
			row.Paint = function() end
			row:SetPaintBackground(false)

			local box = vgui.Create("DCheckBox", row)
			box:SetPos(2, 3)
			box:SetValue(Editing.perms[perm] == true)
			box:SetEnabled(not readonly)
			box.OnChange = function(_, value)
				Editing.perms[perm] = value and true or nil
				Editing.dirty = true
			end

			local label = vgui.Create("DLabel", row)
			label:SetPos(26, 3)
			label:SetSize(width - 42, 18)
			label:SetText(entry.desc ~= "" and string.format("%s — %s", perm, entry.desc) or perm)
			label:SetTextColor(COL.text)
			label:SetMouseInputEnabled(false)

			y = y + 22
		end

		y = y + 8
	end

	canvas:SetSize(width, math.max(y, scroll:GetTall()))
end

refreshGroups = function()
	local list = Refs.groups
	if not IsValid(list) then return end

	list:Clear()

	for _, group in ipairs(Data.groups or {}) do
		local line = list:AddLine(group.title, tostring(group.level), tostring(group.count))
		line.GroupName = group.name
	end

	if PendingSelect then
		for _, group in ipairs(Data.groups or {}) do
			if group.name == PendingSelect then
				SelectedGroup = PendingSelect
				Editing.group = nil
				break
			end
		end

		PendingSelect = nil
	end

	if SelectedGroup then
		local lines = list:GetLines()
		for i = 1, #lines do
			local line = lines[i]
			if line and line.GroupName == SelectedGroup then
				pcall(list.SelectItem, list, line)
				break
			end
		end
	end

	local selected = nil
	for _, group in ipairs(Data.groups or {}) do
		if group.name == SelectedGroup then
			selected = group
			break
		end
	end

	if not selected then
		if IsValid(Refs.groupEditor) then
			rebuildGroupEditor()
		end
		return
	end

	if Editing.group ~= selected.name then
		rebuildGroupEditor()
	else
		updateGroupHeader(selected)
	end
end

local LogsPage = 1
local LogsPageSize = 100

refreshLogs = function()
	local list = Refs.logs
	if not IsValid(list) then return end

	list:Clear()

	local total = 0
	local admins = 0
	local players = 0
	local matches = {}

	for _, record in ipairs(Data.logs or {}) do
		total = total + 1

		local kind = record.kind or "admin"

		if kind == "player" then
			players = players + 1
		else
			admins = admins + 1
		end

		if LogKind == "all" or LogKind == kind then
			local haystack = string.lower((record.actor or "") .. " " .. (record.action or "") .. " " .. (record.target or "") .. " " .. (record.details or ""))

			if LogFilter == "" or string.find(haystack, LogFilter, 1, true) then
				matches[#matches + 1] = record
			end
		end
	end

	local pages = math.max(1, math.ceil(#matches / LogsPageSize))
	LogsPage = math.Clamp(LogsPage or 1, 1, pages)

	local first = (LogsPage - 1) * LogsPageSize + 1
	local last = math.min(#matches, LogsPage * LogsPageSize)

	for index = first, last do
		local record = matches[index]
		local kind = record.kind or "admin"

		local line = list:AddLine(
			os.date("%d.%m %H:%M:%S", tonumber(record.time) or 0),
			kind == "player" and "игрок" or "админ",
			record.actor or "",
			record.action or "",
			record.target ~= "" and record.target or "—",
			record.details or ""
		)

		line.Kind = kind
	end

	if IsValid(Refs.logsInfo) then
		Refs.logsInfo:SetText(string.format("показано %d из %d (стр. %d/%d)  |  админы: %d, игроки: %d", #matches, total, LogsPage, pages, admins, players))
	end

	if IsValid(Refs.logsPage) then
		Refs.logsPage:SetText(LogsPage .. " / " .. pages)
	end

	if IsValid(Refs.logsEmpty) then
		Refs.logsEmpty:SetVisible(#matches == 0)
		Refs.logsEmpty:SetText(total == 0 and "Записей пока нет." or "По фильтру ничего не найдено.")
	end
end

local BansPage = 1
local BansPageSize = 100

refreshBans = function()
	local list = Refs.bans
	if not IsValid(list) then return end

	list:Clear()

	local total = 0
	local active = 0
	local matches = {}

	for _, ban in ipairs(Data.bans or {}) do
		total = total + 1

		if ban.expires <= 0 or ban.expires > os.time() then
			active = active + 1
		end

		local haystack = string.lower(tostring(ban.steamid or "") .. " " .. tostring(ban.name or "") .. " " .. tostring(ban.reason or ""))

		if BanFilter == "" or string.find(haystack, BanFilter, 1, true) then
			matches[#matches + 1] = ban
		end
	end

	local pages = math.max(1, math.ceil(#matches / BansPageSize))
	BansPage = math.Clamp(BansPage or 1, 1, pages)

	local first = (BansPage - 1) * BansPageSize + 1
	local last = math.min(#matches, BansPage * BansPageSize)

	for index = first, last do
		local ban = matches[index]
		local untilText = ban.expires > 0 and os.date("%d.%m.%Y %H:%M", ban.expires) or "навсегда"

		local line = list:AddLine(
			tostring(ban.id),
			ban.steamid,
			ban.name ~= "" and ban.name or "—",
			ban.reason ~= "" and ban.reason or "—",
			untilText
		)
		line.Ban = ban
	end

	if IsValid(Refs.bansInfo) then
		Refs.bansInfo:SetText(string.format("активных %d  |  показано %d из %d (стр. %d/%d)", active, #matches, total, BansPage, pages))
	end

	if IsValid(Refs.bansPage) then
		Refs.bansPage:SetText(BansPage .. " / " .. pages)
	end

	if IsValid(Refs.bansEmpty) then
		Refs.bansEmpty:SetVisible(#matches == 0)
		Refs.bansEmpty:SetText(total == 0 and "Банов нет." or "По фильтру ничего не найдено.")
	end
end

local function refreshHeader()
	if IsValid(Refs.me) then
		Refs.me:SetText(string.format("%s  |  %s  |  уровень %d", Data.me.name or "?", Data.me.title or "?", Data.me.level or 0))
	end

	if Nav.players then Nav.players.Count = tostring(#(Data.players or {})) end
	if Nav.groups then Nav.groups.Count = tostring(#(Data.groups or {})) end
	if Nav.teams then Nav.teams.Count = tostring(#(Data.teams or {})) end
	if Nav.logs then Nav.logs.Count = tostring(#(Data.logs or {})) end
	if Nav.bans then Nav.bans.Count = tostring(#(Data.bans or {})) end

	if Nav.loadout then
		local configured = 0

		for _, entry in pairs(Data.loadouts or {}) do
			if istable(entry) and #entry > 0 then
				configured = configured + 1
			end
		end

		Nav.loadout.Count = configured > 0 and tostring(configured) or ""
	end
end

refreshAll = function()
	local steps = {
		{ "игроки", refreshPlayers },
		{ "карточка", refreshCard },
		{ "группы", refreshGroups },
		{ "команды", refreshTeams },
		{ "URS Loadout", refreshLoadout },
		{ "админ-база", refreshAdminBase },
		{ "заключённые", refreshJail },
		{ "настройки", refreshSettings },
		{ "MOTD", refreshMotd },
		{ "очистка", refreshCleanup },
		{ "пользователь", refreshUser },
		{ "журнал", refreshLogs },
		{ "баны", refreshBans },
		{ "заголовок", refreshHeader },
	}

	for _, step in ipairs(steps) do
		local ok, err = pcall(step[2])

		if not ok then
			MsgN("[AdminNeo] Ошибка обновления (" .. step[1] .. "): " .. tostring(err))
		end
	end

	setStatus(string.format("Игроков: %d  |  Банов: %d  |  Записей: %d",
		#(Data.players or {}), #(Data.bans or {}), #(Data.logs or {})
	))

	timer.Simple(0, function()
		if IsValid(Frame) and AdminNeo.Theme then
			pcall(AdminNeo.Theme.Apply, Frame)
		end
	end)
end

local function renderActions()
	local actions = Refs.actions
	if not IsValid(actions) then return end

	local canvas = actions:GetCanvas()
	canvas:Clear()

	local width = actions:GetWide() - 16
	local y = 0

	if ActionView == "root" then
		for _, section in ipairs(SECTIONS) do
			local available = 0

			for _, action in ipairs(section.actions) do
				if hasPerm(action.perm, action.minLevel) then
					available = available + 1
				end
			end

			local button = vgui.Create("DButton", canvas)
			button:SetPos(0, y)
			button:SetSize(width, 42)
			button:SetText("")
			button.Paint = function(self, w, h)
				draw.RoundedBox(6, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
				draw.SimpleText(section.title, "DermaDefaultBold", 14, h / 2, COL.text, 0, 1)
				draw.SimpleText(string.format("%d  >", available), "DermaDefault", w - 14, h / 2, COL.dim, 2, 1)
			end
			button.DoClick = function()
				ActionView = section.title
				renderActions()
			end

			y = y + 48
		end
	else
		local section = nil

		for _, entry in ipairs(SECTIONS) do
			if entry.title == ActionView then
				section = entry
				break
			end
		end

		if not section then
			ActionView = "root"
			renderActions()
			return
		end

		local back = vgui.Create("DButton", canvas)
		back:SetPos(0, 0)
		back:SetSize(90, 26)
		back:SetText("< Назад")
		back:SetTextColor(COL.text)
		back.Paint = function(self, w, h)
			draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
		end
		back.DoClick = function()
			ActionView = "root"
			renderActions()
		end

		local title = vgui.Create("DLabel", canvas)
		title:SetPos(100, 4)
		title:SetSize(width - 100, 18)
		title:SetFont("DermaDefaultBold")
		title:SetText(string.upper(section.title))
		title:SetTextColor(COL.accent)

		local column, row = 0, 0
		y = 36

		for _, action in ipairs(section.actions) do
			local button = actionButton(canvas, action, 167, 30)
			button:SetPos(column * 175, y + row * 38)

			column = column + 1
			if column >= 2 then
				column = 0
				row = row + 1
			end
		end

		local rows = math.floor((#section.actions - 1) / 2) + 1
		if rows < 1 then rows = 1 end

		y = y + rows * 38
	end

	canvas:SetSize(width, math.max(y, actions:GetTall()))

	if AdminNeo.Theme then
		pcall(AdminNeo.Theme.Apply, canvas)
	end
end

local function buildPlayersTab(parent)
	local search = vgui.Create("DTextEntry", parent)
	search:SetPos(0, 0)
	search:SetSize(440, 28)
	search:SetPlaceholderText("Поиск по нику или группе...")
	search:SetText(SearchText)
	search.OnValueChange = function(self, value)
		SearchText = string.lower(string.Trim(value or ""))
		refreshPlayers()
	end

	local scroll = vgui.Create("DScrollPanel", parent)
	scroll:SetPos(0, 36)
	scroll:SetSize(440, parent:GetTall() - 36)
	scroll.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, Color(22, 25, 31))
	end
	Refs.playerScroll = scroll

	local card = vgui.Create("DPanel", parent)
	card:SetPos(452, 0)
	card:SetSize(parent:GetWide() - 452, 104)
	card.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, COL.card)
		surface.SetDrawColor(COL.line)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	Refs.card = card

	Refs.cardAvatar = avatar(card, nil, 64)
	Refs.cardAvatar:SetPos(14, 20)

	Refs.cardName = vgui.Create("DLabel", card)
	Refs.cardName:SetPos(92, 12)
	Refs.cardName:SetSize(card:GetWide() - 104 - 34, 24)
	Refs.cardName:SetFont("DermaLarge")
	Refs.cardName:SetText("Игрок не выбран")
	Refs.cardName:SetTextColor(COL.text)

	Refs.cardChip = makeChip(card)
	Refs.cardChip:SetPos(92, 44)

	Refs.cardInfo = vgui.Create("DLabel", card)
	Refs.cardInfo:SetPos(92, 70)
	Refs.cardInfo:SetSize(card:GetWide() - 104, 18)
	Refs.cardInfo:SetFont("DermaDefault")
	Refs.cardInfo:SetText("")
	Refs.cardInfo:SetTextColor(COL.dim)
	Refs.cardInfo:SetMouseInputEnabled(true)
	Refs.cardInfo:SetCursor("hand")
	Refs.cardInfo:SetTooltip("Клик — скопировать SteamID")
	Refs.cardInfo.OnMousePressed = function()
		copySteamID(selectedPlayer())
	end

	local copy = vgui.Create("DButton", card)
	copy:SetPos(card:GetWide() - 38, 12)
	copy:SetSize(26, 22)
	copy:SetText("")
	copy.Label = "ID"
	copy.NoTheme = true
	copy.KeepPaint = true
	copy:SetTooltip("Скопировать SteamID в буфер обмена")
	copy.Paint = function(self, w, h)
		local hovered = self:IsHovered()
		local enabled = self:IsEnabled()

		draw.RoundedBox(5, 0, 0, w, h, hovered and enabled and Color(COL.accent.r, COL.accent.g, COL.accent.b, 52) or COL.cardHover)

		surface.SetDrawColor(
			hovered and enabled and COL.accent.r or COL.line.r,
			hovered and enabled and COL.accent.g or COL.line.g,
			hovered and enabled and COL.accent.b or COL.line.b,
			enabled and 190 or 110
		)
		surface.DrawOutlinedRect(0, 0, w, h, 1)

		draw.SimpleText(self.Label or "ID", "DermaDefaultBold", w / 2, h / 2,
			enabled and (hovered and COL.text or COL.dim) or Color(120, 126, 138), 1, 1)
	end
	copy.DoClick = function()
		copySteamID(selectedPlayer())
	end
	Refs.cardCopy = copy

	local actions = vgui.Create("DScrollPanel", parent)
	actions:SetPos(452, 116)
	actions:SetSize(parent:GetWide() - 452, parent:GetTall() - 116)
	actions.Paint = function() end
	actions:SetPaintBackground(false)
	Refs.actions = actions

	renderActions()
end

local function openColorDialog(current, onSubmit)
	local dialog = vgui.Create("DFrame")
	dialog:SetSize(300, 320)
	dialog:Center()
	dialog:SetTitle("Цвет группы")
	dialog:MakePopup()

	local mixer = vgui.Create("DColorMixer", dialog)
	mixer:SetPos(15, 40)
	mixer:SetSize(270, 200)
	mixer:SetColor(current or Color(200, 200, 200))
	mixer:SetAlphaBar(false)

	local apply = vgui.Create("DButton", dialog)
	apply:SetPos(15, 252)
	apply:SetSize(130, 28)
	apply:SetText("Готово")
	apply.DoClick = function()
		local color = mixer:GetColor()
		dialog:Close()
		onSubmit(Color(color.r, color.g, color.b))
	end

	local cancel = vgui.Create("DButton", dialog)
	cancel:SetPos(155, 252)
	cancel:SetSize(130, 28)
	cancel:SetText("Отмена")
	cancel.DoClick = function() dialog:Close() end
end

local function saveGroupDefinition()
	if not SelectedGroup then return end

	if not hasPerm("groups") then
		setStatus("Нет права: groups", COL.bad)
		return
	end

	local perms = {}
	for perm, value in pairs(Editing.perms) do
		if value then perms[#perms + 1] = perm end
	end
	table.sort(perms)

	net.Start("AdminNeo_GroupEdit")
		net.WriteString(util.TableToJSON({
			action = "update",
			group = SelectedGroup,
			title = Editing.title,
			level = Editing.level,
			inherits = Editing.inherits or "",
			team = Editing.team or "",
			color = Editing.color,
			perms = perms,
		}))
	net.SendToServer()
	requestMenuData(0.25)

	Editing.group = nil
	setStatus("Сохранение группы " .. SelectedGroup .. "...")
end

local function deleteGroupDefinition()
	if not SelectedGroup then return end

	if not hasPerm("groups") then
		setStatus("Нет права: groups", COL.bad)
		return
	end

	local name = SelectedGroup

	Derma_Query("Удалить группу " .. name .. "? Игроки будут переведены в базовую группу.", "Удаление группы", "Удалить", function()
		net.Start("AdminNeo_GroupEdit")
			net.WriteString(util.TableToJSON({ action = "delete", group = name }))
		net.SendToServer()

		SelectedGroup = nil
		Editing.group = nil
		setStatus("Группа " .. name .. " удаляется...")
		requestMenuData(0.25)
	end, "Отмена", function() end)
end

local function openNewGroupDialog()
	if not hasPerm("groups") then
		setStatus("Нет права: groups", COL.bad)
		return
	end

	local dialog = vgui.Create("DFrame")
	dialog:SetSize(380, 340)
	dialog:Center()
	dialog:SetTitle("Новая группа")
	dialog:MakePopup()

	local function addLabel(text, y)
		local label = vgui.Create("DLabel", dialog)
		label:SetPos(15, y)
		label:SetSize(340, 18)
		label:SetText(text)
		label:SetTextColor(COL.dim)
	end

	addLabel("Код (латиница, цифры, _ и -)", 40)

	local nameEntry = vgui.Create("DTextEntry", dialog)
	nameEntry:SetPos(15, 58)
	nameEntry:SetSize(350, 24)
	nameEntry:SetPlaceholderText("например helper")

	addLabel("Название в меню", 88)

	local titleEntry = vgui.Create("DTextEntry", dialog)
	titleEntry:SetPos(15, 106)
	titleEntry:SetSize(350, 24)
	titleEntry:SetPlaceholderText("например Помощник")

	addLabel("Уровень (0–99)", 136)

	local levelEntry = vgui.Create("DTextEntry", dialog)
	levelEntry:SetPos(15, 154)
	levelEntry:SetSize(90, 24)
	levelEntry:SetText("0")

	addLabel("Наследование", 184)

	local combo = vgui.Create("DComboBox", dialog)
	combo:SetPos(15, 202)
	combo:SetSize(350, 24)
	combo:AddChoice("— не наследует", "")

	for _, group in ipairs(Data.groups or {}) do
		combo:AddChoice(group.name .. " (" .. group.title .. ")", group.name)
	end

	local create = vgui.Create("DButton", dialog)
	create:SetPos(15, 250)
	create:SetSize(170, 28)
	create:SetText("Создать")
	create.DoClick = function()
		local name = string.lower(string.Trim(nameEntry:GetValue() or ""))
		local title = AdminNeo.CleanText(titleEntry:GetValue(), 32)
		local level = math.Clamp(math.floor(tonumber(levelEntry:GetValue()) or 0), 0, 99)
		local _, _, inherits = combo:GetSelected()

		if name == "" then
			setStatus("Укажите код группы", COL.bad)
			return
		end

		local color = HSVToColor(math.random(0, 359), 0.45, 0.95)

		net.Start("AdminNeo_GroupEdit")
			net.WriteString(util.TableToJSON({
				action = "create",
				name = name,
				title = title ~= "" and title or name,
				level = level,
				inherits = inherits or "",
				color = { color.r, color.g, color.b },
			}))
		net.SendToServer()

		PendingSelect = name
		dialog:Close()
		requestMenuData(0.25)
		setStatus("Создание группы " .. name .. "...")
	end

	local cancel = vgui.Create("DButton", dialog)
	cancel:SetPos(195, 250)
	cancel:SetSize(170, 28)
	cancel:SetText("Отмена")
	cancel.DoClick = function() dialog:Close() end
end

local function buildGroupsTab(parent)
	local list = vgui.Create("DListView", parent)
	list:SetPos(0, 0)
	list:SetSize(360, parent:GetTall() - 40)
	list:AddColumn("Группа")
	list:AddColumn("Ур."):SetWidth(50)
	list:AddColumn("Прав"):SetWidth(50)
	list:SetMultiSelect(false)
	list.OnRowSelected = function(_, _, line)
		if SelectedGroup ~= line.GroupName then
			SelectedGroup = line.GroupName
			Editing.group = nil
			rebuildGroupEditor()
		end
	end
	Refs.groups = list

	local newGroup = vgui.Create("DButton", parent)
	newGroup:SetPos(0, parent:GetTall() - 32)
	newGroup:SetSize(250, 28)
	newGroup:SetText("+ Новая группа")
	newGroup:SetTextColor(COL.text)
	newGroup.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
	end
	newGroup.DoClick = function() openNewGroupDialog() end
	Refs.newGroup = newGroup

	local backup = vgui.Create("DButton", parent)
	backup:SetPos(258, parent:GetTall() - 32)
	backup:SetSize(102, 28)
	backup:SetText("Резерв")
	backup:SetTextColor(COL.text)
	backup.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
	end
	backup.DoClick = function()
		if not hasPerm("groups") then
			return setStatus("Нет права: groups", COL.bad)
		end

		Derma_Query("Резерв прав: группы, доступы игроков и команды.", "Резервная копия", "Снимок", function()
			sendAction("backup", "", "save")
			setStatus("Создаю снимок прав...")
		end, "Восстановить", function()
			Derma_Query("Откатить права к последней резервной копии?", "Восстановление", "Да", function()
				sendAction("backup", "", "restore latest")
				setStatus("Восстанавливаю права...")
			end, "Отмена", function() end)
		end)
	end

	local editor = vgui.Create("DPanel", parent)
	editor:SetPos(372, 0)
	editor:SetSize(parent:GetWide() - 372, parent:GetTall())
	editor.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, COL.card)
	end
	Refs.groupEditor = editor

	local titleLabel = vgui.Create("DLabel", editor)
	titleLabel:SetPos(14, 12)
	titleLabel:SetSize(80, 18)
	titleLabel:SetText("Название")
	titleLabel:SetTextColor(COL.dim)

	Refs.groupTitleEntry = vgui.Create("DTextEntry", editor)
	Refs.groupTitleEntry:SetPos(14, 30)
	Refs.groupTitleEntry:SetSize(editor:GetWide() - 96, 24)
	Refs.groupTitleEntry:SetEnabled(false)
	Refs.groupTitleEntry.OnValueChange = function(self, value)
		Editing.title = AdminNeo.CleanText(value, 32)
	end

	Refs.colorButton = vgui.Create("DButton", editor)
	Refs.colorButton:SetPos(editor:GetWide() - 74, 30)
	Refs.colorButton:SetSize(60, 24)
	Refs.colorButton:SetText("")
	Refs.colorButton.Col = Color(200, 200, 200)
	Refs.colorButton:SetEnabled(false)
	Refs.colorButton.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(self.Col.r, self.Col.g, self.Col.b, 120))
		draw.SimpleText("цвет", "DermaDefault", w / 2, h / 2, Color(255, 255, 255, 210), 1, 1)
	end
	Refs.colorButton.DoClick = function()
		openColorDialog(Refs.colorButton.Col, function(color)
			Refs.colorButton.Col = color
			Editing.color = { color.r, color.g, color.b }
		end)
	end

	local inheritsLabel = vgui.Create("DLabel", editor)
	inheritsLabel:SetPos(14, 62)
	inheritsLabel:SetSize(120, 18)
	inheritsLabel:SetText("Наследует")
	inheritsLabel:SetTextColor(COL.dim)

	Refs.inheritsCombo = vgui.Create("DComboBox", editor)
	Refs.inheritsCombo:SetPos(14, 80)
	Refs.inheritsCombo:SetSize(editor:GetWide() - 28, 24)
	Refs.inheritsCombo:SetEnabled(false)
	Refs.inheritsCombo.OnSelect = function(_, index, value, data)
		if data ~= nil then
			Editing.inherits = data
		end
	end

	Refs.groupName = vgui.Create("DLabel", editor)
	Refs.groupName:SetPos(14, 112)
	Refs.groupName:SetSize(editor:GetWide() - 28, 18)
	Refs.groupName:SetFont("DermaDefault")
	Refs.groupName:SetText("Группа не выбрана")
	Refs.groupName:SetTextColor(COL.dim)

	Refs.groupHint = vgui.Create("DLabel", editor)
	Refs.groupHint:SetPos(14, 112)
	Refs.groupHint:SetSize(editor:GetWide() - 28, 18)
	Refs.groupHint:SetFont("DermaDefault")
	Refs.groupHint:SetText("")
	Refs.groupHint:SetTextColor(COL.dim)
	Refs.groupHint:SetContentAlignment(6)

	local levelLabel = vgui.Create("DLabel", editor)
	levelLabel:SetPos(14, 136)
	levelLabel:SetSize(60, 18)
	levelLabel:SetText("Уровень")
	levelLabel:SetTextColor(COL.dim)

	Refs.levelEntry = vgui.Create("DTextEntry", editor)
	Refs.levelEntry:SetPos(84, 132)
	Refs.levelEntry:SetSize(70, 24)
	Refs.levelEntry:SetText("0")
	Refs.levelEntry:SetEnabled(false)
	Refs.levelEntry.OnValueChange = function(self, value)
		Editing.level = math.Clamp(math.floor(tonumber(value) or 0), 0, 99)
	end

	local teamLabel = vgui.Create("DLabel", editor)
	teamLabel:SetPos(170, 136)
	teamLabel:SetSize(80, 18)
	teamLabel:SetText("Команда")
	teamLabel:SetTextColor(COL.dim)

	Refs.teamCombo = vgui.Create("DComboBox", editor)
	Refs.teamCombo:SetPos(170, 132)
	Refs.teamCombo:SetSize(editor:GetWide() - 184, 24)
	Refs.teamCombo:SetEnabled(false)
	Refs.teamCombo.OnSelect = function(_, index, value, data)
		if data ~= nil then
			Editing.team = data
		end
	end

	local permsLabel = vgui.Create("DLabel", editor)
	permsLabel:SetPos(14, 166)
	permsLabel:SetSize(120, 18)
	permsLabel:SetFont("DermaDefaultBold")
	permsLabel:SetText("Права")
	permsLabel:SetTextColor(COL.accent)

	Refs.permScroll = vgui.Create("DScrollPanel", editor)
	Refs.permScroll:SetPos(14, 186)
	Refs.permScroll:SetSize(editor:GetWide() - 28, editor:GetTall() - 238)

	Refs.saveGroup = vgui.Create("DButton", editor)
	Refs.saveGroup:SetPos(14, editor:GetTall() - 42)
	Refs.saveGroup:SetSize(150, 28)
	Refs.saveGroup:SetText("Сохранить")
	Refs.saveGroup:SetTextColor(COL.text)
	Refs.saveGroup:SetEnabled(false)
	Refs.saveGroup.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or Color(40, 46, 58))
	end
	Refs.saveGroup.DoClick = function() saveGroupDefinition() end

	Refs.deleteGroup = vgui.Create("DButton", editor)
	Refs.deleteGroup:SetPos(172, editor:GetTall() - 42)
	Refs.deleteGroup:SetSize(150, 28)
	Refs.deleteGroup:SetText("Удалить")
	Refs.deleteGroup:SetTextColor(COL.bad)
	Refs.deleteGroup:SetEnabled(false)
	Refs.deleteGroup.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and Color(60, 40, 44) or Color(38, 32, 36))
	end
	Refs.deleteGroup.DoClick = function() deleteGroupDefinition() end
end

local function buildLogsTab(parent)
	local width = parent:GetWide()

	local title = vgui.Create("DLabel", parent)
	title:SetPos(0, 2)
	title:SetSize(260, 20)
	title:SetFont("DermaDefaultBold")
	title:SetText("Журнал действий")
	title:SetTextColor(COL.text)

	Refs.logsInfo = vgui.Create("DLabel", parent)
	Refs.logsInfo:SetPos(0, 2)
	Refs.logsInfo:SetSize(width - 300, 20)
	Refs.logsInfo:SetFont("DermaDefault")
	Refs.logsInfo:SetTextColor(COL.dim)
	Refs.logsInfo:SetContentAlignment(6)
	Refs.logsInfo:SetText("")

	local chips = {}

	local function makeChip(kind, text, x, w)
		local chip = vgui.Create("DButton", parent)
		chip:SetPos(x, 30)
		chip:SetSize(w, 26)
		chip:SetText("")
		chip.Label = text
		chip.NoTheme = true
		chip.KeepPaint = true
		chip.Kind = kind

		chip.Paint = function(self, ww, hh)
			local active = LogKind == kind
			local bg = active and Color(COL.accent.r, COL.accent.g, COL.accent.b, 46) or (self:IsHovered() and COL.cardHover or COL.card)

			draw.RoundedBox(6, 0, 0, ww, hh, bg)

			if active then
				surface.SetDrawColor(COL.accent.r, COL.accent.g, COL.accent.b, 200)
				surface.DrawRect(0, hh - 2, ww, 2)
			end

			draw.SimpleText(self.Label or "", "DermaDefaultBold", ww / 2, hh / 2, active and COL.text or COL.dim, 1, 1)
		end

		chip.DoClick = function()
			LogKind = kind
			LogsPage = 1
			refreshLogs()
		end

		chips[#chips + 1] = chip
	end

	makeChip("all", "Все", 0, 74)
	makeChip("admin", "Админы", 80, 96)
	makeChip("player", "Игроки", 182, 96)

	local search = vgui.Create("DTextEntry", parent)
	search:SetPos(288, 30)
	search:SetSize(math.max(width - 288 - 306, 140), 26)
	search:SetPlaceholderText("Поиск: игрок, действие, причина...")
	search.OnValueChange = function(self, value)
		LogFilter = string.lower(string.Trim(value or ""))
		LogsPage = 1
		refreshLogs()
	end

	local refresh = makeFlatButton(parent, "Обновить")
	refresh:SetPos(width - 300, 30)
	refresh:SetSize(108, 26)
	refresh.DoClick = function()
		requestMenuData(0)
		setStatus("Обновление журнала...")
	end

	local clear = vgui.Create("DButton", parent)
	clear:SetPos(width - 186, 30)
	clear:SetSize(186, 26)
	clear:SetText("")
	clear.Label = "Очистить журнал"
	clear.NoTheme = true
	clear.KeepPaint = true
	clear.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, self:IsHovered() and Color(64, 40, 44) or Color(38, 32, 36))
		if self:IsHovered() then
			surface.SetDrawColor(COL.bad.r, COL.bad.g, COL.bad.b, 160)
			surface.DrawRect(0, h - 2, w, 2)
		end
		draw.SimpleText(self.Label or "", "DermaDefaultBold", w / 2, h / 2, COL.bad, 1, 1)
	end
	clear.DoClick = function()
		if not hasPerm("clearlogs") then
			return setStatus("Нет права: clearlogs", COL.bad)
		end

		Derma_Query("Очистить журнал действий?", "Очистка журнала", "Очистить", function()
			sendAction("clearlogs", "", "yes")
			setStatus("Журнал очищается...")
		end, "Отмена", function() end)
	end

	Refs.logsPrev = makeFlatButton(parent, "<")
	Refs.logsPrev:SetPos(width - 300, 62)
	Refs.logsPrev:SetSize(30, 24)
	Refs.logsPrev.DoClick = function()
		LogsPage = math.max(1, (LogsPage or 1) - 1)
		refreshLogs()
	end

	Refs.logsPage = vgui.Create("DLabel", parent)
	Refs.logsPage:SetPos(width - 266, 62)
	Refs.logsPage:SetSize(80, 24)
	Refs.logsPage:SetFont("DermaDefault")
	Refs.logsPage:SetTextColor(COL.dim)
	Refs.logsPage:SetText("1 / 1")

	Refs.logsNext = makeFlatButton(parent, ">")
	Refs.logsNext:SetPos(width - 182, 62)
	Refs.logsNext:SetSize(30, 24)
	Refs.logsNext.DoClick = function()
		LogsPage = (LogsPage or 1) + 1
		refreshLogs()
	end

	Refs.logsEmpty = vgui.Create("DLabel", parent)
	Refs.logsEmpty:SetPos(0, 106)
	Refs.logsEmpty:SetSize(width, 40)
	Refs.logsEmpty:SetFont("DermaDefault")
	Refs.logsEmpty:SetTextColor(COL.dim)
	Refs.logsEmpty:SetText("Записей нет.")
	Refs.logsEmpty:SetVisible(false)

	local list = vgui.Create("DListView", parent)
	list:SetPos(0, 100)
	list:SetSize(width, parent:GetTall() - 100)
	list:AddColumn("Время"):SetWidth(110)
	list:AddColumn("Тип"):SetWidth(90)
	list:AddColumn("Кто"):SetWidth(140)
	list:AddColumn("Действие"):SetWidth(150)
	list:AddColumn("Цель"):SetWidth(120)
	list:AddColumn("Детали")
	list:SetMultiSelect(false)
	list:SetSortable(true)
	Refs.logs = list
end

local function buildBansTab(parent)
	local width = parent:GetWide()

	local title = vgui.Create("DLabel", parent)
	title:SetPos(0, 2)
	title:SetSize(260, 20)
	title:SetFont("DermaDefaultBold")
	title:SetText("Баны")
	title:SetTextColor(COL.text)

	Refs.bansInfo = vgui.Create("DLabel", parent)
	Refs.bansInfo:SetPos(0, 2)
	Refs.bansInfo:SetSize(width - 240, 20)
	Refs.bansInfo:SetFont("DermaDefault")
	Refs.bansInfo:SetTextColor(COL.dim)
	Refs.bansInfo:SetContentAlignment(6)
	Refs.bansInfo:SetText("")

	local search = vgui.Create("DTextEntry", parent)
	search:SetPos(0, 30)
	search:SetSize(math.max(width - 236, 160), 26)
	search:SetPlaceholderText("Поиск по нику, SteamID или причине...")
	search.OnValueChange = function(self, value)
		BanFilter = string.lower(string.Trim(value or ""))
		BansPage = 1
		refreshBans()
	end

	local unban = makeFlatButton(parent, "Разбанить выбранного")
	unban:SetPos(width - 226, 30)
	unban:SetSize(226, 26)
	unban.DoClick = function()
		if not hasPerm("unban") then
			return setStatus("Нет права: unban", COL.bad)
		end

		if not SelectedBan then
			return setStatus("Выберите бан в списке", COL.bad)
		end

		Derma_Query("Снять бан с " .. SelectedBan.steamid .. "?", "Разбан", "Да", function()
			sendAction("unban", SelectedBan.steamid, "снято через меню")
		end, "Отмена", function() end)
	end

	Refs.bansPrev = makeFlatButton(parent, "<")
	Refs.bansPrev:SetPos(width - 160, 64)
	Refs.bansPrev:SetSize(30, 24)
	Refs.bansPrev.DoClick = function()
		BansPage = math.max(1, (BansPage or 1) - 1)
		refreshBans()
	end

	Refs.bansPage = vgui.Create("DLabel", parent)
	Refs.bansPage:SetPos(width - 126, 64)
	Refs.bansPage:SetSize(70, 24)
	Refs.bansPage:SetFont("DermaDefault")
	Refs.bansPage:SetTextColor(COL.dim)
	Refs.bansPage:SetText("1 / 1")

	Refs.bansNext = makeFlatButton(parent, ">")
	Refs.bansNext:SetPos(width - 52, 64)
	Refs.bansNext:SetSize(30, 24)
	Refs.bansNext.DoClick = function()
		BansPage = (BansPage or 1) + 1
		refreshBans()
	end

	Refs.bansEmpty = vgui.Create("DLabel", parent)
	Refs.bansEmpty:SetPos(0, 100)
	Refs.bansEmpty:SetSize(width, 40)
	Refs.bansEmpty:SetFont("DermaDefault")
	Refs.bansEmpty:SetTextColor(COL.dim)
	Refs.bansEmpty:SetText("Банов нет.")
	Refs.bansEmpty:SetVisible(false)

	local list = vgui.Create("DListView", parent)
	list:SetPos(0, 96)
	list:SetSize(width, parent:GetTall() - 96)
	list:AddColumn("ID"):SetWidth(55)
	list:AddColumn("SteamID"):SetWidth(175)
	list:AddColumn("Ник"):SetWidth(160)
	list:AddColumn("Причина"):SetWidth(240)
	list:AddColumn("До")
	list:SetMultiSelect(false)
	list.OnRowSelected = function(_, _, line)
		SelectedBan = line.Ban
	end
	Refs.bans = list
end

local function selectedTeamEntry(name)
	name = name or SelectedTeam
	if not name then return nil end

	for _, team in ipairs(Data.teams or {}) do
		if team.name == name then return team end
	end

	return nil
end

local function sendTeamAction(payload)
	net.Start("AdminNeo_TeamEdit")
		net.WriteString(util.TableToJSON(payload))
	net.SendToServer()
	requestMenuData(0.25)
end

local function openNewTeamDialog()
	if not hasPerm("teams") then
		setStatus("Нет права: teams", COL.bad)
		return
	end

	local dialog = vgui.Create("DFrame")
	dialog:SetSize(380, 214)
	dialog:Center()
	dialog:SetTitle("Новая команда")
	dialog:MakePopup()

	local label = vgui.Create("DLabel", dialog)
	label:SetPos(15, 40)
	label:SetSize(340, 18)
	label:SetText("Название команды")
	label:SetTextColor(COL.dim)

	local entry = vgui.Create("DTextEntry", dialog)
	entry:SetPos(15, 58)
	entry:SetSize(350, 24)
	entry:SetPlaceholderText("например Juggernaut")

	local colorValue = HSVToColor(math.random(0, 359), 0.5, 0.95)

	local colorButton = vgui.Create("DButton", dialog)
	colorButton:SetPos(15, 94)
	colorButton:SetSize(170, 28)
	colorButton:SetText("")
	colorButton.Col = Color(colorValue.r, colorValue.g, colorValue.b)
	colorButton.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(self.Col.r, self.Col.g, self.Col.b, 170))
		draw.SimpleText("цвет команды", "DermaDefault", w / 2, h / 2, Color(255, 255, 255, 225), 1, 1)
	end
	colorButton.DoClick = function()
		openColorDialog(colorButton.Col, function(color)
			colorButton.Col = color
		end)
	end

	local create = vgui.Create("DButton", dialog)
	create:SetPos(15, 136)
	create:SetSize(170, 28)
	create:SetText("Создать")
	create.DoClick = function()
		local name = AdminNeo.CleanText(entry:GetValue(), 32)

		if #name < 2 then
			setStatus("Название: минимум 2 символа", COL.bad)
			return
		end

		local col = colorButton.Col
		sendTeamAction({
			action = "create",
			name = name,
			color = { col.r, col.g, col.b },
			groups = {},
			values = {},
		})

		PendingTeam = name
		dialog:Close()
		setStatus("Создание команды " .. name .. "...")
	end

	local cancel = vgui.Create("DButton", dialog)
	cancel:SetPos(195, 136)
	cancel:SetSize(170, 28)
	cancel:SetText("Отмена")
	cancel.DoClick = function() dialog:Close() end
end

local function saveTeamDefinition()
	if not SelectedTeam then return end

	if not hasPerm("teams") then
		setStatus("Нет права: teams", COL.bad)
		return
	end

	local groups = {}
	for name, value in pairs(TeamEditing.groups) do
		if value then groups[#groups + 1] = name end
	end
	table.sort(groups)

	local newName = AdminNeo.CleanText(TeamEditing.name, 32)

	PendingTeam = newName
	sendTeamAction({
		action = "update",
		name = SelectedTeam,
		newName = newName,
		color = TeamEditing.color,
		groups = groups,
		values = TeamEditing.values,
	})

	TeamEditing.team = nil
	setStatus("Сохранение команды " .. SelectedTeam .. "...")
end

local function deleteTeamDefinition()
	if not SelectedTeam then return end

	if not hasPerm("teams") then
		setStatus("Нет права: teams", COL.bad)
		return
	end

	local name = SelectedTeam

	Derma_Query("Удалить команду " .. name .. "? Игроки её групп потеряют команду.", "Удаление команды", "Удалить", function()
		sendTeamAction({ action = "delete", name = name })

		SelectedTeam = nil
		TeamEditing.team = nil
		setStatus("Команда " .. name .. " удаляется...")
	end, "Отмена", function() end)
end

rebuildTeamEditor = function()
	if not IsValid(Refs.teamEditor) then return end

	local team = selectedTeamEntry()
	local readonly = not hasPerm("teams")

	if not team then
		if IsValid(Refs.teamEmpty) then Refs.teamEmpty:SetVisible(true) end
		if IsValid(Refs.teamGroupsLabel) then Refs.teamGroupsLabel:SetVisible(false) end
		if IsValid(Refs.teamValuesLabel) then Refs.teamValuesLabel:SetVisible(false) end
		if IsValid(Refs.teamNameEntry) then
			Refs.teamNameEntry:SetText("")
			Refs.teamNameEntry:SetEnabled(false)
		end
		if IsValid(Refs.teamColorButton) then
			Refs.teamColorButton:SetEnabled(false)
		end
		if IsValid(Refs.teamGroupsScroll) then
			Refs.teamGroupsScroll:SetVisible(false)
			Refs.teamGroupsScroll:GetCanvas():Clear()
		end
		if IsValid(Refs.teamValuesScroll) then
			Refs.teamValuesScroll:SetVisible(false)
			Refs.teamValuesScroll:GetCanvas():Clear()
		end
		if IsValid(Refs.saveTeam) then Refs.saveTeam:SetEnabled(false) end
		if IsValid(Refs.deleteTeam) then Refs.deleteTeam:SetEnabled(false) end
		return
	end

	if IsValid(Refs.teamEmpty) then Refs.teamEmpty:SetVisible(false) end
	if IsValid(Refs.teamGroupsLabel) then Refs.teamGroupsLabel:SetVisible(true) end
	if IsValid(Refs.teamValuesLabel) then Refs.teamValuesLabel:SetVisible(true) end
	if IsValid(Refs.teamGroupsScroll) then Refs.teamGroupsScroll:SetVisible(true) end
	if IsValid(Refs.teamValuesScroll) then Refs.teamValuesScroll:SetVisible(true) end

	if TeamEditing.team ~= team.name then
		TeamEditing.team = team.name
		TeamEditing.name = team.name
		TeamEditing.color = { team.color[1], team.color[2], team.color[3] }
		TeamEditing.groups = {}
		TeamEditing.values = {}

		for _, name in ipairs(team.groups or {}) do
			TeamEditing.groups[name] = true
		end

		for key, value in pairs(team.values or {}) do
			TeamEditing.values[key] = value
		end
	end

	Refs.teamNameEntry:SetText(TeamEditing.name)
	Refs.teamNameEntry:SetEnabled(not readonly)

	Refs.teamColorButton.Col = Color(TeamEditing.color[1], TeamEditing.color[2], TeamEditing.color[3])
	Refs.teamColorButton:SetEnabled(not readonly)

	local groupsScroll = Refs.teamGroupsScroll
	local groupsCanvas = groupsScroll:GetCanvas()
	groupsCanvas:Clear()

	local groupsWidth = groupsScroll:GetWide() - 16
	local groupsY = 0

	for _, group in ipairs(Data.groups or {}) do
		local row = vgui.Create("DPanel", groupsCanvas)
		row:SetPos(0, groupsY)
		row:SetSize(groupsWidth, 22)
		row.Paint = function() end
		row:SetPaintBackground(false)

		local box = vgui.Create("DCheckBox", row)
		box:SetPos(2, 3)
		box:SetValue(TeamEditing.groups[group.name] == true)
		box:SetEnabled(not readonly)
		box.OnChange = function(_, value)
			TeamEditing.groups[group.name] = value and true or nil
		end

		local text = vgui.Create("DLabel", row)
		text:SetPos(26, 3)
		text:SetSize(groupsWidth - 30, 18)
		text:SetText(string.format("%s (%s)", group.title, group.name))
		text:SetTextColor(COL.text)
		text:SetMouseInputEnabled(false)

		groupsY = groupsY + 24
	end

	groupsCanvas:SetSize(groupsWidth, math.max(groupsY, groupsScroll:GetTall()))

	local valuesScroll = Refs.teamValuesScroll
	local valuesCanvas = valuesScroll:GetCanvas()
	valuesCanvas:Clear()

	local valuesWidth = valuesScroll:GetWide() - 16
	local valuesY = 0

	for _, key in ipairs(Data.teamKeys or {}) do
		local def = (Data.teamDefaults or {})[key]
		local placeholder = "по умолчанию"

		if def and key ~= "model" then
			placeholder = "по умолчанию: " .. tostring(def[1])
		end

		local keyLabel = vgui.Create("DLabel", valuesCanvas)
		keyLabel:SetPos(2, valuesY + 5)
		keyLabel:SetSize(104, 18)
		keyLabel:SetText(key)
		keyLabel:SetTextColor(COL.dim)
		keyLabel:SetMouseInputEnabled(false)

		local entry = vgui.Create("DTextEntry", valuesCanvas)
		entry:SetPos(110, valuesY + 1)
		entry:SetSize(valuesWidth - 114, 24)
		entry:SetPlaceholderText(placeholder)
		entry:SetEnabled(not readonly)

		local value = TeamEditing.values[key]
		entry:SetText(value ~= nil and tostring(value) or "")

		entry.OnValueChange = function(_, text)
			text = string.Trim(text or "")

			if text == "" then
				TeamEditing.values[key] = nil
			else
				TeamEditing.values[key] = text
			end
		end

		valuesY = valuesY + 30
	end

	valuesCanvas:SetSize(valuesWidth, math.max(valuesY, valuesScroll:GetTall()))

	if IsValid(Refs.saveTeam) then Refs.saveTeam:SetEnabled(not readonly) end
	if IsValid(Refs.deleteTeam) then Refs.deleteTeam:SetEnabled(not readonly) end
end

refreshTeams = function()
	local list = Refs.teams
	if not IsValid(list) then return end

	list:Clear()

	for _, team in ipairs(Data.teams or {}) do
		local line = list:AddLine(team.name, tostring(#(team.groups or {})))
		line.TeamName = team.name
	end

	if PendingTeam and selectedTeamEntry(PendingTeam) then
		SelectedTeam = PendingTeam
		PendingTeam = nil
	end

	if SelectedTeam and not selectedTeamEntry() then
		SelectedTeam = nil
	end

	if SelectedTeam then
		local lines = list:GetLines()
		for i = 1, #lines do
			local line = lines[i]
			if line and line.TeamName == SelectedTeam then
				pcall(list.SelectItem, list, line)
				break
			end
		end
	end

	rebuildTeamEditor()
end

local function buildTeamsTab(parent)
	local list = vgui.Create("DListView", parent)
	list:SetPos(0, 0)
	list:SetSize(300, parent:GetTall() - 40)
	list:AddColumn("Команда")
	list:AddColumn("Групп"):SetWidth(60)
	list:SetMultiSelect(false)
	list.OnRowSelected = function(_, _, line)
		if SelectedTeam ~= line.TeamName then
			SelectedTeam = line.TeamName
			rebuildTeamEditor()
		end
	end
	Refs.teams = list

	local newTeam = vgui.Create("DButton", parent)
	newTeam:SetPos(0, parent:GetTall() - 32)
	newTeam:SetSize(145, 28)
	newTeam:SetText("+ Новая команда")
	newTeam:SetTextColor(COL.text)
	newTeam.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
	end
	newTeam.DoClick = function() openNewTeamDialog() end

	local removeTeam = vgui.Create("DButton", parent)
	removeTeam:SetPos(155, parent:GetTall() - 32)
	removeTeam:SetSize(145, 28)
	removeTeam:SetText("Удалить")
	removeTeam:SetTextColor(COL.bad)
	removeTeam.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and Color(60, 40, 44) or Color(38, 32, 36))
	end
	removeTeam.DoClick = function() deleteTeamDefinition() end

	local editor = vgui.Create("DPanel", parent)
	editor:SetPos(312, 0)
	editor:SetSize(parent:GetWide() - 312, parent:GetTall())
	editor.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, COL.card)
	end
	Refs.teamEditor = editor

	local nameLabel = vgui.Create("DLabel", editor)
	nameLabel:SetPos(14, 12)
	nameLabel:SetSize(120, 18)
	nameLabel:SetText("Название")
	nameLabel:SetTextColor(COL.dim)

	Refs.teamNameEntry = vgui.Create("DTextEntry", editor)
	Refs.teamNameEntry:SetPos(14, 30)
	Refs.teamNameEntry:SetSize(editor:GetWide() - 96, 24)
	Refs.teamNameEntry:SetEnabled(false)
	Refs.teamNameEntry.OnValueChange = function(_, value)
		TeamEditing.name = AdminNeo.CleanText(value, 32)
	end

	Refs.teamColorButton = vgui.Create("DButton", editor)
	Refs.teamColorButton:SetPos(editor:GetWide() - 74, 30)
	Refs.teamColorButton:SetSize(60, 24)
	Refs.teamColorButton:SetText("")
	Refs.teamColorButton.Col = Color(220, 220, 220)
	Refs.teamColorButton:SetEnabled(false)
	Refs.teamColorButton.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(self.Col.r, self.Col.g, self.Col.b, 120))
		draw.SimpleText("цвет", "DermaDefault", w / 2, h / 2, Color(255, 255, 255, 210), 1, 1)
	end
	Refs.teamColorButton.DoClick = function()
		openColorDialog(Refs.teamColorButton.Col, function(color)
			Refs.teamColorButton.Col = color
			TeamEditing.color = { color.r, color.g, color.b }
		end)
	end

	local groupsLabel = vgui.Create("DLabel", editor)
	groupsLabel:SetPos(14, 62)
	groupsLabel:SetSize(editor:GetWide() - 28, 18)
	groupsLabel:SetText("Группы в команде (группа входит только в одну команду)")
	groupsLabel:SetTextColor(COL.dim)
	Refs.teamGroupsLabel = groupsLabel

	Refs.teamGroupsScroll = vgui.Create("DScrollPanel", editor)
	Refs.teamGroupsScroll:SetPos(14, 80)
	Refs.teamGroupsScroll:SetSize(editor:GetWide() - 28, 146)

	local valuesLabel = vgui.Create("DLabel", editor)
	valuesLabel:SetPos(14, 236)
	valuesLabel:SetSize(editor:GetWide() - 28, 18)
	valuesLabel:SetFont("DermaDefaultBold")
	valuesLabel:SetText("Параметры команды (пусто = по умолчанию)")
	valuesLabel:SetTextColor(COL.accent)
	Refs.teamValuesLabel = valuesLabel

	Refs.teamValuesScroll = vgui.Create("DScrollPanel", editor)
	Refs.teamValuesScroll:SetPos(14, 256)
	Refs.teamValuesScroll:SetSize(editor:GetWide() - 28, editor:GetTall() - 300)

	Refs.teamEmpty = vgui.Create("DLabel", editor)
	Refs.teamEmpty:SetPos(14, 62)
	Refs.teamEmpty:SetSize(editor:GetWide() - 28, 70)
	Refs.teamEmpty:SetWrap(true)
	Refs.teamEmpty:SetText("Выберите команду слева, чтобы настроить её группы и параметры, или создайте новую кнопкой «+ Новая команда».")
	Refs.teamEmpty:SetTextColor(COL.dim)

	Refs.saveTeam = vgui.Create("DButton", editor)
	Refs.saveTeam:SetPos(14, editor:GetTall() - 42)
	Refs.saveTeam:SetSize(150, 28)
	Refs.saveTeam:SetText("Сохранить")
	Refs.saveTeam:SetTextColor(COL.text)
	Refs.saveTeam:SetEnabled(false)
	Refs.saveTeam.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or Color(40, 46, 58))
	end
	Refs.saveTeam.DoClick = function() saveTeamDefinition() end

	Refs.deleteTeam = vgui.Create("DButton", editor)
	Refs.deleteTeam:SetPos(172, editor:GetTall() - 42)
	Refs.deleteTeam:SetSize(150, 28)
	Refs.deleteTeam:SetText("Удалить")
	Refs.deleteTeam:SetTextColor(COL.bad)
	Refs.deleteTeam:SetEnabled(false)
	Refs.deleteTeam.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and Color(60, 40, 44) or Color(38, 32, 36))
	end
	Refs.deleteTeam.DoClick = function() deleteTeamDefinition() end
end

local function sendCvarValue(name, value)
	net.Start("AdminNeo_SetCvar")
		net.WriteString(util.TableToJSON({ cvar = name, value = value }))
	net.SendToServer()

	setStatus(string.format("%s → %s", name, tostring(value)))
end

local function saveMotdSettings(clear)
	local payload = {
		url = IsValid(Refs.motdEntry) and string.Trim(Refs.motdEntry:GetValue() or "") or "",
		onJoin = IsValid(Refs.motdOnJoin) and Refs.motdOnJoin:GetChecked() and true or false,
		delay = IsValid(Refs.motdDelay) and (tonumber(Refs.motdDelay:GetValue()) or 2) or 2,
		clear = clear and true or false,
	}
	net.Start("AdminNeo_MotdSave")
		net.WriteString(util.TableToJSON(payload))
	net.SendToServer()

	setStatus("Сохранение MOTD...")
end

function makeFlatButton(parent, text, color)
	local button = vgui.Create("DButton", parent)
	button:SetText(text)
	button:SetTextColor(color or COL.text)
	button.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
	end

	return button
end

local function motdBuilderPayload()
	return {
		title = IsValid(Refs.motdTitle) and Refs.motdTitle:GetValue() or "",
		welcome = IsValid(Refs.motdWelcome) and Refs.motdWelcome:GetValue() or "",
		rules = IsValid(Refs.motdRules) and Refs.motdRules:GetValue() or "",
		showStaff = IsValid(Refs.motdStaff) and Refs.motdStaff:GetChecked() and true or false,
		showAddons = IsValid(Refs.motdAddons) and Refs.motdAddons:GetChecked() and true or false,
		showInfo = IsValid(Refs.motdInfo) and Refs.motdInfo:GetChecked() and true or false,
	}
end

local function generateMotd()
	net.Start("AdminNeo_MotdBuild")
		net.WriteString(util.TableToJSON(motdBuilderPayload()))
	net.SendToServer()

	setStatus("Сборка MOTD...")
end

local function buildMotdTab(parent)
	local motdLabel = vgui.Create("DLabel", parent)
	motdLabel:SetPos(0, 0)
	motdLabel:SetSize(parent:GetWide(), 20)
	motdLabel:SetFont("DermaDefaultBold")
	motdLabel:SetText("MOTD — страница для игроков")
	motdLabel:SetTextColor(COL.accent)

	local urlLabel = vgui.Create("DLabel", parent)
	urlLabel:SetPos(0, 28)
	urlLabel:SetSize(60, 18)
	urlLabel:SetText("URL")
	urlLabel:SetTextColor(COL.dim)

	Refs.motdEntry = vgui.Create("DTextEntry", parent)
	Refs.motdEntry:SetPos(46, 25)
	Refs.motdEntry:SetSize(parent:GetWide() - 46, 24)
	Refs.motdEntry:SetPlaceholderText("https://example.com/motd — пусто = страница из конструктора")

	Refs.motdOnJoin = vgui.Create("DCheckBoxLabel", parent)
	Refs.motdOnJoin:SetPos(0, 58)
	Refs.motdOnJoin:SetText("Показывать при входе")
	pcall(function() Refs.motdOnJoin:SetTextColor(COL.text) end)
	Refs.motdOnJoin:SizeToContents()

	local delayLabel = vgui.Create("DLabel", parent)
	delayLabel:SetPos(200, 58)
	delayLabel:SetSize(110, 18)
	delayLabel:SetText("задержка, сек")
	delayLabel:SetTextColor(COL.dim)

	Refs.motdDelay = vgui.Create("DTextEntry", parent)
	Refs.motdDelay:SetPos(312, 55)
	Refs.motdDelay:SetSize(60, 24)
	Refs.motdDelay:SetNumeric(true)

	local saveMotd = makeFlatButton(parent, "Сохранить")
	saveMotd:SetPos(parent:GetWide() - 262, 55)
	saveMotd:SetSize(126, 26)
	saveMotd.DoClick = function()
		saveMotdSettings(false)
	end

	local showMotd = makeFlatButton(parent, "Показать мне")
	showMotd:SetPos(parent:GetWide() - 128, 55)
	showMotd:SetSize(128, 26)
	showMotd.DoClick = function()
		sendAction("motd", "", "")
		setStatus("Открываю MOTD...")
	end

	Refs.motdHint = vgui.Create("DLabel", parent)
	Refs.motdHint:SetPos(0, 94)
	Refs.motdHint:SetSize(parent:GetWide() - 280, 46)
	Refs.motdHint:SetWrap(true)
	Refs.motdHint:SetText("Файл data/adminneo/motd.txt: ссылка http(s), готовый HTML или страница, собранная ниже. Команды: !motd, !motd <url>, !motd on|off|delay N|clear.")
	Refs.motdHint:SetTextColor(COL.dim)

	local resetMotd = makeFlatButton(parent, "Сбросить на встроенную")
	resetMotd:SetPos(parent:GetWide() - 262, 94)
	resetMotd:SetSize(262, 26)
	resetMotd.DoClick = function()
		if IsValid(Refs.motdEntry) then
			Refs.motdEntry:SetText("")
		end

		saveMotdSettings(true)
	end

	local builderLabel = vgui.Create("DLabel", parent)
	builderLabel:SetPos(0, 146)
	builderLabel:SetSize(parent:GetWide(), 20)
	builderLabel:SetFont("DermaDefaultBold")
	builderLabel:SetText("Конструктор страницы")
	builderLabel:SetTextColor(COL.accent)

	local titleLabel = vgui.Create("DLabel", parent)
	titleLabel:SetPos(0, 172)
	titleLabel:SetSize(110, 18)
	titleLabel:SetText("Заголовок")
	titleLabel:SetTextColor(COL.dim)

	Refs.motdTitle = vgui.Create("DTextEntry", parent)
	Refs.motdTitle:SetPos(116, 169)
	Refs.motdTitle:SetSize(parent:GetWide() - 116, 24)
	Refs.motdTitle:SetPlaceholderText("по умолчанию — hostname сервера")

	local welcomeLabel = vgui.Create("DLabel", parent)
	welcomeLabel:SetPos(0, 202)
	welcomeLabel:SetSize(110, 18)
	welcomeLabel:SetText("Приветствие")
	welcomeLabel:SetTextColor(COL.dim)

	Refs.motdWelcome = vgui.Create("DTextEntry", parent)
	Refs.motdWelcome:SetPos(116, 199)
	Refs.motdWelcome:SetSize(parent:GetWide() - 116, 24)

	local rulesLabel = vgui.Create("DLabel", parent)
	rulesLabel:SetPos(0, 232)
	rulesLabel:SetSize(110, 18)
	rulesLabel:SetText("Правила, по строке")
	rulesLabel:SetTextColor(COL.dim)

	Refs.motdRules = vgui.Create("DTextEntry", parent)
	Refs.motdRules:SetPos(116, 229)
	Refs.motdRules:SetSize(parent:GetWide() - 116, 96)
	Refs.motdRules:SetMultiline(true)

	Refs.motdStaff = vgui.Create("DCheckBoxLabel", parent)
	Refs.motdStaff:SetPos(0, 338)
	Refs.motdStaff:SetText("Раздел «Персонал»")
	pcall(function() Refs.motdStaff:SetTextColor(COL.text) end)
	Refs.motdStaff:SizeToContents()

	Refs.motdAddons = vgui.Create("DCheckBoxLabel", parent)
	Refs.motdAddons:SetPos(220, 338)
	Refs.motdAddons:SetText("Раздел «Аддоны сервера»")
	pcall(function() Refs.motdAddons:SetTextColor(COL.text) end)
	Refs.motdAddons:SizeToContents()

	Refs.motdInfo = vgui.Create("DCheckBoxLabel", parent)
	Refs.motdInfo:SetPos(430, 338)
	Refs.motdInfo:SetText("Информация о сервере")
	pcall(function() Refs.motdInfo:SetTextColor(COL.text) end)
	Refs.motdInfo:SizeToContents()

	local build = makeFlatButton(parent, "Собрать страницу")
	build:SetPos(116, 372)
	build:SetSize(200, 28)
	build.DoClick = function()
		generateMotd()
	end

	local buildHint = vgui.Create("DLabel", parent)
	buildHint:SetPos(328, 378)
	buildHint:SetSize(parent:GetWide() - 328, 40)
	buildHint:SetWrap(true)
	buildHint:SetText("Соберёт HTML из заголовка, правил и выбранных разделов и запишет его в motd.txt.")
	buildHint:SetTextColor(COL.dim)
end

local function sendPref(key, value)
	net.Start("AdminNeo_Prefs")
		net.WriteString(key)
		net.WriteUInt(value and 1 or 0, 1)
	net.SendToServer()

	setStatus("Личная настройка сохранена: " .. key)
end

local function buildCleanupTab(parent)
	local header = vgui.Create("DLabel", parent)
	header:SetPos(0, 0)
	header:SetSize(parent:GetWide(), 20)
	header:SetFont("DermaDefaultBold")
	header:SetText("Очистка карты")
	header:SetTextColor(COL.accent)

	local hint = vgui.Create("DLabel", parent)
	hint:SetPos(0, 24)
	hint:SetSize(parent:GetWide(), 20)
	hint:SetText("Удаляет объекты по типам, как вкладка «Очистка» в меню спавна.")
	hint:SetTextColor(COL.dim)

	Refs.cleanupAll = makeFlatButton(parent, "Очистить всё")
	Refs.cleanupAll:SetPos(0, 50)
	Refs.cleanupAll:SetSize(160, 26)
	Refs.cleanupAll.DoClick = function()
		net.Start("AdminNeo_Cleanup")
			net.WriteString("all")
		net.SendToServer()
		setStatus("Полная очистка...")
	end

	Refs.cleanupScroll = vgui.Create("DScrollPanel", parent)
	Refs.cleanupScroll:SetPos(0, 88)
	Refs.cleanupScroll:SetSize(parent:GetWide(), parent:GetTall() - 92)
end

refreshCleanup = function()
	local scroll = Refs.cleanupScroll
	if not IsValid(scroll) then return end

	local canvas = scroll:GetCanvas()
	canvas:Clear()

	local width = scroll:GetWide() - 16
	local y = 0

	if not hasPerm("cleanup") then
		local label = vgui.Create("DLabel", canvas)
		label:SetPos(2, 4)
		label:SetSize(width, 40)
		label:SetWrap(true)
		label:SetText("Нет права: cleanup")
		label:SetTextColor(COL.dim)

		canvas:SetSize(width, scroll:GetTall())
		return
	end

	local entries = Data.cleanup or {}

	if #entries == 0 then
		local label = vgui.Create("DLabel", canvas)
		label:SetPos(2, 4)
		label:SetSize(width, 40)
		label:SetWrap(true)
		label:SetText("Список типов пуст — объекты на карте ещё не созданы.")
		label:SetTextColor(COL.dim)

		canvas:SetSize(width, scroll:GetTall())
		return
	end

	for _, entry in ipairs(entries) do
		local row = vgui.Create("DPanel", canvas)
		row:SetPos(0, y)
		row:SetSize(width, 26)
		row.Paint = function() end
		row:SetPaintBackground(false)

		local label = vgui.Create("DLabel", row)
		label:SetPos(2, 5)
		label:SetSize(width - 210, 18)
		label:SetText(string.format("%s — %d", entry.name, entry.count))
		label:SetTextColor(COL.text)
		label:SetMouseInputEnabled(false)

		local button = makeFlatButton(row, "Очистить")
		button:SetPos(width - 140, 1)
		button:SetSize(130, 24)
		button.DoClick = function()
			net.Start("AdminNeo_Cleanup")
				net.WriteString(entry.id)
			net.SendToServer()
			setStatus("Очистка: " .. entry.name)
		end

		y = y + 28
	end

	canvas:SetSize(width, math.max(y, scroll:GetTall()))
end

local function buildUserTab(parent)
	local header = vgui.Create("DLabel", parent)
	header:SetPos(0, 0)
	header:SetSize(parent:GetWide(), 20)
	header:SetFont("DermaDefaultBold")
	header:SetText("Личные настройки")
	header:SetTextColor(COL.accent)

	Refs.userMotd = vgui.Create("DCheckBoxLabel", parent)
	Refs.userMotd:SetPos(0, 36)
	Refs.userMotd:SetText("Показывать MOTD при входе")
	pcall(function() Refs.userMotd:SetTextColor(COL.text) end)
	Refs.userMotd:SizeToContents()

	Refs.userTags = vgui.Create("DCheckBoxLabel", parent)
	Refs.userTags:SetPos(0, 68)
	Refs.userTags:SetText("Показывать префикс группы в чате")
	pcall(function() Refs.userTags:SetTextColor(COL.text) end)
	Refs.userTags:SizeToContents()

	local hint = vgui.Create("DLabel", parent)
	hint:SetPos(0, 108)
	hint:SetSize(parent:GetWide() - 20, 60)
	hint:SetWrap(true)
	hint:SetText("Эти настройки личные: они действуют только для вас и сохраняются на сервере. Администрация их не меняет.")
	hint:SetTextColor(COL.dim)
end

refreshUser = function()
	local prefs = Data.prefs or {}

	if IsValid(Refs.userMotd) then
		Refs.userMotd.OnChange = nil
		Refs.userMotd:SetChecked(prefs.motdOnJoin ~= false)
		Refs.userMotd.OnChange = function(_, value)
			sendPref("motdOnJoin", value)
		end
	end

	if IsValid(Refs.userTags) then
		Refs.userTags.OnChange = nil
		Refs.userTags:SetChecked(prefs.chatTags ~= false)
		Refs.userTags.OnChange = function(_, value)
			sendPref("chatTags", value)
		end
	end
end

local AwaitKey = false
local AwaitKeyRelease = false
local HotkeyDown = false
local HotkeySuppress = false

local function updateOpenKeyButton()
	if not IsValid(Refs.openKeyButton) then return end

	local key = tonumber(ClientSettings.openKey) or 0

	if key == 0 then
		Refs.openKeyButton:SetText("Не назначена")
	else
		Refs.openKeyButton:SetText(input.GetKeyName and input.GetKeyName(key) or ("Клавиша " .. key))
	end
end

local function startKeyCapture()
	AwaitKey = true
	AwaitKeyRelease = input.IsMouseDown(MOUSE_LEFT) and true or false
	HotkeySuppress = true
	HotkeyDown = true

	if IsValid(Refs.openKeyButton) then
		Refs.openKeyButton:SetText("Нажмите клавишу...")
		pcall(function() Refs.openKeyButton:RequestFocus() end)
	end
end

local refreshDarkRP

local function findPlayerBySteamID(steamid)
	for _, ply in ipairs(player.GetAll()) do
		if ply:SteamID64() == steamid then
			return ply
		end
	end

	return nil
end

local function buildDarkRPTab(parent)
	local width = parent:GetWide()

	Refs.darkrpInfo = vgui.Create("DLabel", parent)
	Refs.darkrpInfo:SetPos(0, 0)
	Refs.darkrpInfo:SetSize(width, 20)
	Refs.darkrpInfo:SetFont("DermaDefaultBold")
	Refs.darkrpInfo:SetTextColor(COL.accent)
	Refs.darkrpInfo:SetText("DarkRP: выберите игрока слева")

	Refs.darkrpMoney = vgui.Create("DTextEntry", parent)
	Refs.darkrpMoney:SetPos(0, 30)
	Refs.darkrpMoney:SetSize(140, 26)
	Refs.darkrpMoney:SetText("1000")
	Refs.darkrpMoney:SetPlaceholderText("сумма")

	local give = makeFlatButton(parent, "Выдать")
	give:SetPos(148, 30)
	give:SetSize(100, 26)
	give.DoClick = function()
		local entry = selectedPlayer()
		local ent = entry and findPlayerBySteamID(entry.steamid)
		local amount = math.floor(tonumber(Refs.darkrpMoney:GetText() or "") or 0)

		if not IsValid(ent) or amount == 0 then
			return setStatus("Выберите онлайн-игрока и сумму", COL.bad)
		end

		net.Start("AdminNeo_DarkRP")
			net.WriteString("money")
			net.WriteEntity(ent)
			net.WriteInt(math.Clamp(amount, -100000000, 100000000), 32)
		net.SendToServer()
		setStatus("Изменяю баланс...")
	end

	Refs.darkrpJob = vgui.Create("DComboBox", parent)
	Refs.darkrpJob:SetPos(0, 66)
	Refs.darkrpJob:SetSize(240, 26)
	Refs.darkrpJob:SetValue("Работа...")

	for index, jobTable in pairs(RPExtraTeams or {}) do
		if istable(jobTable) then
			Refs.darkrpJob:AddChoice(jobTable.name or ("Работа #" .. index), index)
		end
	end

	local setJob = makeFlatButton(parent, "Сменить работу")
	setJob:SetPos(248, 66)
	setJob:SetSize(160, 26)
	setJob.DoClick = function()
		local entry = selectedPlayer()
		local ent = entry and findPlayerBySteamID(entry.steamid)
		local _, job = Refs.darkrpJob:GetSelected()

		if not IsValid(ent) or not job then
			return setStatus("Выберите игрока и работу", COL.bad)
		end

		net.Start("AdminNeo_DarkRP")
			net.WriteString("job")
			net.WriteEntity(ent)
			net.WriteUInt(job, 16)
		net.SendToServer()
		setStatus("Меняю работу...")
	end

	refreshDarkRP = function()
		if not IsValid(Refs.darkrpInfo) then return end

		local entry = selectedPlayer()
		local ent = entry and findPlayerBySteamID(entry.steamid)

		if not IsValid(ent) then
			Refs.darkrpInfo:SetText("DarkRP: выберите игрока слева")
			return
		end

		local money = 0
		local job = "?"

		if ent.getDarkRPVar then
			money = ent:getDarkRPVar("money") or 0
			job = ent:getDarkRPVar("job") or "?"
		end

		Refs.darkrpInfo:SetText(string.format("%s | работа: %s | деньги: %d", entry.name or "?", tostring(job), tonumber(money) or 0))
	end
end

local function buildSettingsTab(parent)
	local settingsLabel = vgui.Create("DLabel", parent)
	settingsLabel:SetPos(0, 0)
	settingsLabel:SetSize(parent:GetWide(), 20)
	settingsLabel:SetFont("DermaDefaultBold")
	settingsLabel:SetText("Песочница и параметры сервера")
	settingsLabel:SetTextColor(COL.accent)

	local keyLabel = vgui.Create("DLabel", parent)
	keyLabel:SetPos(0, 26)
	keyLabel:SetSize(150, 20)
	keyLabel:SetText("Клавиша меню:")
	keyLabel:SetTextColor(COL.dim)

	Refs.openKeyButton = makeFlatButton(parent, "Не назначена")
	Refs.openKeyButton:SetPos(152, 24)
	Refs.openKeyButton:SetSize(180, 26)
	Refs.openKeyButton.DoClick = function()
		startKeyCapture()
	end

	Refs.openKeyButton.OnKeyCodePressed = function(self, code)
		if not AwaitKey then return end

		AwaitKey = false
		HotkeySuppress = true
		HotkeyDown = true
		ClientSettings.openKey = code
		saveClientSettings()
		updateOpenKeyButton()

		if IsValid(Refs.openKeyButton) then
			pcall(Refs.openKeyButton.KillFocus, Refs.openKeyButton)
		end
	end

	local clearKey = makeFlatButton(parent, "Убрать")
	clearKey:SetPos(340, 24)
	clearKey:SetSize(90, 26)
	clearKey.DoClick = function()
		ClientSettings.openKey = 0
		saveClientSettings()
		updateOpenKeyButton()
	end

	updateOpenKeyButton()

	local chatNotify = vgui.Create("DCheckBoxLabel", parent)
	chatNotify:SetPos(0, 52)
	chatNotify:SetText("Уведомления в чат")
	chatNotify:SetConVar("adminneo_chat_notify")
	chatNotify:SetValue(GetConVar("adminneo_chat_notify"):GetBool())
	pcall(function() chatNotify:SetTextColor(COL.text) end)
	chatNotify:SizeToContents()

	local plates = vgui.Create("DCheckBoxLabel", parent)
	plates:SetPos(0, 74)
	plates:SetText("Плашки наказаний")
	plates:SetValue(not GetConVar("adminneo_plate_enable") or GetConVar("adminneo_plate_enable"):GetBool())
	pcall(function() plates:SetTextColor(COL.text) end)
	plates:SizeToContents()
	plates.OnChange = function(_, value)
		RunConsoleCommand("adminneo_plate_enable", value and "1" or "0")
	end

	Refs.plateOffset = vgui.Create("DTextEntry", parent)
	Refs.plateOffset:SetPos(500, 52)
	Refs.plateOffset:SetSize(90, 22)
	Refs.plateOffset:SetText(tostring(GetConVar("adminneo_plate_offset") and GetConVar("adminneo_plate_offset"):GetInt() or 0))
	Refs.plateOffset:SetPlaceholderText("сдвиг")
	Refs.plateOffset.OnEnter = function(self)
		RunConsoleCommand("adminneo_plate_offset", tostring(math.Clamp(math.floor(tonumber(self:GetText() or "0") or 0), -400, 400)))
	end

	Refs.silentConsole = vgui.Create("DCheckBoxLabel", parent)
	Refs.silentConsole:SetPos(240, 52)
	Refs.silentConsole:SetText("Тишина в консоли сервера")
	Refs.silentConsole:SetValue(Data.silentConsole and true or false)
	pcall(function() Refs.silentConsole:SetTextColor(COL.text) end)
	Refs.silentConsole:SizeToContents()
	Refs.silentConsole.OnChange = function(_, value)
		net.Start("AdminNeo_SilentConsole")
			net.WriteBit(value and true or false)
		net.SendToServer()
	end

	Refs.settingsScroll = vgui.Create("DScrollPanel", parent)
	Refs.settingsScroll:SetPos(0, 100)
	Refs.settingsScroll:SetSize(parent:GetWide(), parent:GetTall() - 104)
end

refreshMotd = function()
	if IsValid(Refs.motdEntry) then
		local motd = Data.motd or {}

		if motd.html then
			Refs.motdEntry:SetText("")
			Refs.motdEntry:SetPlaceholderText("задан HTML-файл data/adminneo/motd.txt")
		elseif motd.builtin then
			Refs.motdEntry:SetText("")
			Refs.motdEntry:SetPlaceholderText("встроенная страница — введите URL, чтобы заменить")
		else
			Refs.motdEntry:SetText(motd.url or "")
			Refs.motdEntry:SetPlaceholderText("https://example.com/motd")
		end
	end

	if IsValid(Refs.motdOnJoin) then
		Refs.motdOnJoin:SetChecked(Data.motd and Data.motd.onJoin ~= false)
	end

	if IsValid(Refs.motdDelay) then
		Refs.motdDelay:SetText(tostring((Data.motd and Data.motd.delay) or 2))
	end

	local builder = (Data.motd and Data.motd.builder) or {}

	if IsValid(Refs.motdTitle) then
		Refs.motdTitle:SetText(builder.title or "")
	end

	if IsValid(Refs.motdWelcome) then
		Refs.motdWelcome:SetText(builder.welcome or "")
	end

	if IsValid(Refs.motdRules) then
		Refs.motdRules:SetText(builder.rules or "")
	end

	if IsValid(Refs.motdStaff) then
		Refs.motdStaff:SetText(string.format("Раздел «Персонал» (в игре: %d)", (Data.motd and Data.motd.staffCount) or 0))
		Refs.motdStaff:SetChecked(builder.showStaff and true or false)
		Refs.motdStaff:SizeToContents()
	end

	if IsValid(Refs.motdAddons) then
		Refs.motdAddons:SetText(string.format("Раздел «Аддоны сервера» (%d)", (Data.motd and Data.motd.addonCount) or 0))
		Refs.motdAddons:SetChecked(builder.showAddons and true or false)
		Refs.motdAddons:SizeToContents()
	end

	if IsValid(Refs.motdInfo) then
		Refs.motdInfo:SetChecked(builder.showInfo ~= false)
	end
end

refreshSettings = function()
	if IsValid(Refs.silentConsole) then
		Refs.silentConsole:SetValue(Data.silentConsole and true or false)
	end

	local scroll = Refs.settingsScroll
	if not IsValid(scroll) then return end

	local canvas = scroll:GetCanvas()
	canvas:Clear()

	local width = scroll:GetWide() - 16
	local y = 0
	local entries = Data.serverSettings or {}

	if #entries == 0 then
		local hint = vgui.Create("DLabel", canvas)
		hint:SetPos(2, 4)
		hint:SetSize(width, 40)
		hint:SetWrap(true)
		hint:SetText("Нет доступных параметров: нужен аддон Sandbox или права settings.")
		hint:SetTextColor(COL.dim)

		canvas:SetSize(width, scroll:GetTall())
		return
	end

	local lastCategory = nil

	for _, entry in ipairs(entries) do
		local category = entry.category or "Прочее"

		if category ~= lastCategory then
			lastCategory = category

			local header = vgui.Create("DLabel", canvas)
			header:SetPos(2, y + 4)
			header:SetSize(width, 18)
			header:SetFont("DermaDefaultBold")
			header:SetText(category)
			header:SetTextColor(COL.accent)
			header:SetMouseInputEnabled(false)

			y = y + 24
		end

		local row = vgui.Create("DPanel", canvas)
		row:SetPos(8, y)
		row:SetSize(width - 8, 26)
		row.Paint = function() end
		row:SetPaintBackground(false)

		local label = vgui.Create("DLabel", row)
		label:SetPos(0, 5)
		label:SetSize(width - 160, 18)
		label:SetText(string.format("%s (%s)", entry.label or entry.cvar, entry.cvar))
		label:SetTextColor(COL.text)
		label:SetMouseInputEnabled(false)

		if entry.type == "bool" then
			local box = vgui.Create("DCheckBox", row)
			box:SetPos(width - 60, 5)
			box:SetValue(tonumber(entry.value) == 1)
			box.OnChange = function(_, value)
				sendCvarValue(entry.cvar, value and 1 or 0)
			end
		else
			local input = vgui.Create("DTextEntry", row)
			input:SetPos(width - 150, 1)
			input:SetSize(96, 24)
			input:SetNumeric(true)
			input:SetText(tostring(entry.value))

			local apply = makeFlatButton(row, "OK")
			apply:SetPos(width - 48, 1)
			apply:SetSize(40, 24)
			apply.DoClick = function()
				sendCvarValue(entry.cvar, tonumber(input:GetValue()) or entry.value)
			end

			input.OnEnter = function()
				apply:DoClick()
			end
		end

		y = y + 28
	end

	canvas:SetSize(width, math.max(y, scroll:GetTall()))
end

local function buildServerTab(parent)
	local y = 0

	for _, action in ipairs(SERVER_ACTIONS) do
		local button = vgui.Create("DButton", parent)
		button:SetPos(0, y)
		button:SetSize(260, 32)
		button:SetText(action.label)
		button:SetTextColor(COL.text)
		button.Paint = function(self, w, h)
			draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
		end
		button.DoClick = function() runServerAction(action) end

		local hint = vgui.Create("DLabel", parent)
		hint:SetPos(276, y + 7)
		hint:SetSize(parent:GetWide() - 280, 18)
		hint:SetText(action.hint or "")
		hint:SetTextColor(COL.dim)

		y = y + 44
	end
end

local WeaponCatalog = nil
local WeaponIconCache = {}

local function validMaterialPath(path)
	if type(path) ~= "string" or path == "" or path == "weapons/swep" then return nil end

	path = string.gsub(path, "^materials/", "")
	path = string.gsub(path, "%.(png|jpg|jpeg|vtf)$", "")

	local mat = Material(path)
	if not mat or mat:IsError() then return nil end

	return path
end

local function entityIconPath(class)
	local base = "entities/" .. class
	local mat = Material(base)

	if mat and not mat:IsError() then
		return base
	end

	for _, ext in ipairs({ "png", "jpg" }) do
		local filePath = "materials/entities/" .. class .. "." .. ext

		if file.Exists(filePath, "GAME") then
			local matPath = "entities/" .. class .. "." .. ext
			local image = Material(matPath)

			if image and not image:IsError() then
				return matPath
			end
		end
	end

	return nil
end

local function weaponIconPath(tbl, class)
	local entity = entityIconPath(class)
	if entity then return entity end

	if validMaterialPath(tbl.WepSelectIcon) then return tbl.WepSelectIcon end
	if validMaterialPath(tbl.IconOverride) then return tbl.IconOverride end

	return nil
end

local function cachedWeaponIcon(tbl, class)
	local cached = WeaponIconCache[class]

	if cached ~= nil then
		return cached or nil
	end

	local path = weaponIconPath(tbl, class)
	WeaponIconCache[class] = path or false

	return path
end

local function firstModel(value)
	if type(value) == "string" then return value end

	if istable(value) then
		for _, entry in ipairs(value) do
			if type(entry) == "string" then return entry end
		end
	end

	return nil
end

local function resolveWeaponModel(tbl)
	local world = firstModel(tbl.WorldModel)
	local view = firstModel(tbl.ViewModel)
	local single = firstModel(tbl.Model)

	if world and world ~= "" and world ~= "models/weapons/w_pistol.mdl" then
		return world
	end

	if view and view ~= "" then
		return view
	end

	if single and single ~= "" then
		return single
	end

	return nil
end

local BaseWeapons = {
	weapon_crowbar = true,
	weapon_pistol = true,
	weapon_smg1 = true,
	weapon_357 = true,
	weapon_ar2 = true,
	weapon_crossbow = true,
	weapon_shotgun = true,
	weapon_rpg = true,
	weapon_frag = true,
	weapon_grenade = true,
	weapon_physcannon = true,
	weapon_physgun = true,
	weapon_bugbait = true,
	weapon_stunstick = true,
	weapon_camera = true,
	gmod_tool = true,
}

local HL2Weapons = {
	weapon_crowbar = true,
	weapon_pistol = true,
	weapon_smg1 = true,
	weapon_357 = true,
	weapon_ar2 = true,
	weapon_crossbow = true,
	weapon_shotgun = true,
	weapon_rpg = true,
	weapon_frag = true,
	weapon_grenade = true,
	weapon_physcannon = true,
	weapon_bugbait = true,
	weapon_stunstick = true,
}

local GModWeapons = {
	weapon_physgun = true,
	weapon_camera = true,
	gmod_tool = true,
}

local function weaponCatalog()
	if WeaponCatalog then return WeaponCatalog end

	local catalog = {}
	local blacklist = {
		weapon_base = true,
		weapon_hl2 = true,
		weapon_csbase = true,
	}

	for class, tbl in pairs(list.Get("Weapon") or {}) do
		if not blacklist[class] and istable(tbl) and tbl.PrintName and tbl.PrintName ~= "" and not string.find(string.lower(tostring(tbl.Category or "")), "ai weapons", 1, true) then
			local category = tostring(tbl.Category or "")
			if category == "" then category = "Оружие" end

			local cleaned = string.gsub(category, "^#", "")
			local token = string.match(cleaned, "^spawnmenu%.category%.(.+)$")

			if token then
				local known = {
					other = "Прочее",
					weapons = "Оружие",
					tools = "Инструменты",
					entities = "Объекты",
					vehicles = "Транспорт",
					construction = "Постройки",
					effects = "Эффекты",
					postprocess = "Постобработка",
				}

				category = known[string.lower(token)] or (string.upper(string.sub(token, 1, 1)) .. string.sub(token, 2))
			elseif cleaned ~= category then
				category = cleaned
			end

			if category == cleaned then
				local key = string.gsub(cleaned, ",", ".")
				local phrase = language.GetPhrase(key)

				if phrase and phrase ~= "" and phrase ~= key then
					category = phrase
				elseif key ~= cleaned then
					category = key
				end
			end

			catalog[#catalog + 1] = {
				class = class,
				name = tostring(tbl.PrintName),
				category = category,
				tbl = tbl,
				model = resolveWeaponModel(tbl),
			}
		end
	end

	table.sort(catalog, function(a, b)
		local left = string.lower(a.name)
		local right = string.lower(b.name)

		if left == right then return a.class < b.class end
		return left < right
	end)

	WeaponCatalog = catalog
	table.sort(catalog, function(a, b)
		local pa = BaseWeapons[a.class] and 1 or 2
		local pb = BaseWeapons[b.class] and 1 or 2

		if pa ~= pb then return pa < pb end
		if a.category ~= b.category then return a.category < b.category end

		return string.lower(a.name) < string.lower(b.name)
	end)

	return catalog
end

local function loadoutDraftFromData()
	LoadoutEditing = {}
	LoadoutOrder = {}
	LoadoutPrimary = nil

	if not SelectedLoadoutGroup then return end

	local entry = Data.loadouts and Data.loadouts[SelectedLoadoutGroup]
	if not istable(entry) then return end

	for index, class in ipairs(entry) do
		if index == 1 then
			LoadoutPrimary = class
		end

		LoadoutEditing[class] = true
		LoadoutOrder[#LoadoutOrder + 1] = class
	end
end

local function refreshLoadoutRows()
	if not Refs.loadoutGroupsTiles or not IsValid(Refs.loadoutScroll) then return end

	local width = Refs.loadoutScroll:GetWide() - 16
	local tileW, tileH, gap = 76, 88, 6
	local columns = math.max(1, math.floor((width + gap) / (tileW + gap)))
	local y = 0

	local category = LoadoutCategoryFilter

	for _, group in ipairs(Refs.loadoutGroupsTiles) do
		local visible = {}
		local catOk = category == "all" or group.category == category

		for _, item in ipairs(group.tiles) do
			local entry = item.entry
			local haystack = string.lower(entry.name .. " " .. entry.class .. " " .. tostring(group.category))
			local show = catOk
				and (LoadoutFilter == "" or string.find(haystack, LoadoutFilter, 1, true) ~= nil)
				and (not LoadoutOnlySelected or LoadoutEditing[entry.class] == true)

			item.tile:SetVisible(show)

			if show then
				visible[#visible + 1] = item
			end
		end

		group.header:SetVisible(#visible > 0)

		if #visible > 0 then
			group.header:SetPos(0, y)
			group.header:SetSize(width, 18)
			y = y + 20

			for index, item in ipairs(visible) do
				local column = (index - 1) % columns
				local row = math.floor((index - 1) / columns)
				item.tile:SetPos(column * (tileW + gap), y + row * (tileH + gap))
			end

			y = y + math.ceil(#visible / columns) * (tileH + gap) + 6
		end
	end

	if IsValid(Refs.loadoutCount) then
		local picked = 0

		for _ in pairs(LoadoutEditing) do
			picked = picked + 1
		end

		Refs.loadoutCount:SetText("Выбрано: " .. picked)
	end

	Refs.loadoutScroll:GetCanvas():SetSize(width, math.max(y, Refs.loadoutScroll:GetTall()))
end

local function refreshPrimaryChoices()
	local combo = Refs.loadoutPrimary
	if not IsValid(combo) then return end

	combo.Updating = true
	combo:Clear()

	local selected = nil
	local index = 0

	for _, entry in ipairs(weaponCatalog()) do
		if LoadoutEditing[entry.class] then
			combo:AddChoice(string.format("%s (%s)", entry.name, entry.class), entry.class)
			index = index + 1

			if entry.class == LoadoutPrimary then
				selected = index
			end
		end
	end

	if not selected then
		LoadoutPrimary = nil
	end

	if selected then
		combo:ChooseOptionID(selected)
	end

	combo.Updating = false
	combo:SetEnabled(SelectedLoadoutGroup ~= nil and hasPerm("loadout"))
end

local function rebuildLoadoutEditor()
	if IsValid(Refs.loadoutTitle) then
		local group = nil

		for _, entry in ipairs(Data.groups or {}) do
			if entry.name == SelectedLoadoutGroup then
				group = entry
				break
			end
		end

		if group then
			Refs.loadoutTitle:SetText(string.format("%s — %s (уровень %d)", group.name, group.title, group.level or 0))
		else
			Refs.loadoutTitle:SetText("Выберите группу слева")
		end
	end

	refreshPrimaryChoices()
	refreshLoadoutRows()

	local editable = SelectedLoadoutGroup ~= nil and hasPerm("loadout")

	if IsValid(Refs.loadoutSave) then Refs.loadoutSave:SetEnabled(editable) end
	if IsValid(Refs.loadoutPrimary) then Refs.loadoutPrimary:SetEnabled(editable) end
	if IsValid(Refs.loadoutTest) then Refs.loadoutTest:SetEnabled(SelectedLoadoutGroup ~= nil) end

	if IsValid(Refs.loadoutReplace) then
		LoadoutReplaceUpdating = true
		Refs.loadoutReplace:SetChecked(Data.loadoutReplace ~= false)
		pcall(function() Refs.loadoutReplace:SetEnabled(hasPerm("loadout")) end)
		LoadoutReplaceUpdating = false
	end
end

local function queueLoadoutRebuild()
	timer.Create("AdminNeo_LoadoutRebuild", 0.15, 1, function()
		if not IsValid(Refs.loadoutScroll) then return end

		Refs.loadoutTilesBuilt = false
		Refs.loadoutGroupsTiles = nil
		Refs.loadoutScroll:GetCanvas():Clear()

		if Refs.buildLoadoutTiles then
			Refs.buildLoadoutTiles()

			if Refs.loadoutTilesBuilt then
				refreshLoadoutRows()
			end
		end
	end)
end

local function ensureLoadoutTiles()
	if Refs.loadoutTilesBuilt or not IsValid(Refs.loadoutScroll) then return end

	Refs.loadoutTilesBuilt = true
	Refs.loadoutGroupsTiles = {}

	local canvas = Refs.loadoutScroll:GetCanvas()
	local catalog = weaponCatalog()
	local byClass = {}
	local groups = {}
	local order = {}
	local catRank = {}

	for _, entry in ipairs(catalog) do
		byClass[entry.class] = entry
	end

	local selected = {}
	local seenSel = {}

	for _, class in ipairs(LoadoutOrder) do
		if LoadoutEditing[class] and byClass[class] and not seenSel[class] then
			seenSel[class] = true
			selected[#selected + 1] = byClass[class]
		end
	end

	for _, entry in ipairs(catalog) do
		if LoadoutEditing[entry.class] and not seenSel[entry.class] then
			seenSel[entry.class] = true
			selected[#selected + 1] = entry
		end
	end

	if #selected > 0 then
		groups["Выбранное"] = selected
		order[#order + 1] = "Выбранное"
	end

	for _, entry in ipairs(catalog) do
		local category = entry.category or "Оружие"

		if not groups[category] then
			groups[category] = {}
			order[#order + 1] = category
		end

		groups[category][#groups[category] + 1] = entry

		if HL2Weapons[entry.class] then
			catRank[category] = math.min(catRank[category] or 9, 2)
		elseif GModWeapons[entry.class] then
			catRank[category] = math.min(catRank[category] or 9, 3)
		end
	end

	table.sort(order, function(a, b)
		if a == "Выбранное" then return true end
		if b == "Выбранное" then return false end

		local ra = catRank[a] or 4
		local rb = catRank[b] or 4

		if ra ~= rb then return ra < rb end

		return a < b
	end)

	for _, category in ipairs(order) do
		local header = vgui.Create("DLabel", canvas)
		header:SetFont("DermaDefaultBold")
		header:SetText(string.format("%s (%d)", category, #groups[category]))
		header:SetTextColor(COL.accent)
		header:SetMouseInputEnabled(false)

		local bucket = { category = category, header = header, tiles = {} }

		for _, entry in ipairs(groups[category]) do
			local tile = vgui.Create("DButton", canvas)
			tile:SetSize(76, 88)
			tile:SetText("")
			tile.Class = entry.class
			pcall(function() tile:SetTooltip(entry.class) end)

			tile.Paint = function(self, w, h)
				local selected = LoadoutEditing[entry.class] == true
				local background = selected and Color(COL.accent.r, COL.accent.g, COL.accent.b, 40) or (self:IsHovered() and COL.cardHover or Color(28, 32, 42))

				draw.RoundedBox(6, 0, 0, w, h, background)

				if selected then
					surface.SetDrawColor(COL.accent)
					surface.DrawOutlinedRect(0, 0, w, h, 2)
				end
			end

			tile.DoClick = function()
				if LoadoutEditing[entry.class] then
					LoadoutEditing[entry.class] = nil

					for i, class in ipairs(LoadoutOrder) do
						if class == entry.class then
							table.remove(LoadoutOrder, i)
							break
						end
					end

					if LoadoutPrimary == entry.class then
						LoadoutPrimary = nil
					end
				else
					LoadoutEditing[entry.class] = true

					if not table.HasValue(LoadoutOrder, entry.class) then
						LoadoutOrder[#LoadoutOrder + 1] = entry.class
					end
				end

				refreshPrimaryChoices()
				queueLoadoutRebuild()
				queueAutosave()
			end

			tile.DoRightClick = function()
				LoadoutEditing[entry.class] = true

				if not table.HasValue(LoadoutOrder, entry.class) then
					LoadoutOrder[#LoadoutOrder + 1] = entry.class
				end

				LoadoutPrimary = entry.class
				refreshPrimaryChoices()
				queueLoadoutRebuild()
				queueAutosave()
			end

			local iconPath = cachedWeaponIcon(entry.tbl, entry.class)

			if iconPath then
				local image = vgui.Create("DImage", tile)
				image:SetPos(12, 4)
				image:SetSize(52, 52)
				image:SetMaterial(Material(iconPath))
				image:SetKeepAspect(true)
				image:SetMouseInputEnabled(false)
			elseif entry.model then
				local icon = vgui.Create("SpawnIcon", tile)
				icon:SetPos(12, 4)
				icon:SetSize(52, 52)
				icon:SetMouseInputEnabled(false)
				pcall(function() icon:SetModel(entry.model) end)
			else
				local initials = ""

				for word in string.gmatch(entry.name, "%S+") do
					initials = initials .. string.upper(string.sub(word, 1, 1))

					if #initials >= 2 then break end
				end

				if initials == "" then initials = "?" end

				local placeholder = vgui.Create("DLabel", tile)
				placeholder:SetPos(0, 6)
				placeholder:SetSize(88, 60)
				placeholder:SetFont("DermaLarge")
				placeholder:SetText(initials)
				placeholder:SetTextColor(COL.accent)
				placeholder:SetContentAlignment(5)
				placeholder:SetMouseInputEnabled(false)
			end

			local label = vgui.Create("DLabel", tile)
			label:SetPos(2, 56)
			label:SetSize(72, 30)
			label:SetWrap(true)
			label:SetFont("DermaDefault")
			label:SetText(entry.name)
			label:SetTextColor(COL.text)
			label:SetMouseInputEnabled(false)
			label:SetContentAlignment(5)

			bucket.tiles[#bucket.tiles + 1] = { entry = entry, tile = tile }
		end

		Refs.loadoutGroupsTiles[#Refs.loadoutGroupsTiles + 1] = bucket
	end

	refreshPrimaryChoices()
	refreshLoadoutRows()
end

local function saveLoadout(silent, applyLive)
	if not SelectedLoadoutGroup then
		setStatus("Сначала выберите группу", COL.bad)
		return
	end

	if not hasPerm("loadout") then
		setStatus("Нет права: loadout", COL.bad)
		return
	end

	local ordered = {}

	if LoadoutPrimary and LoadoutEditing[LoadoutPrimary] then
		ordered[#ordered + 1] = LoadoutPrimary
	end

	for _, class in ipairs(LoadoutOrder) do
		if LoadoutEditing[class] and class ~= LoadoutPrimary and not table.HasValue(ordered, class) then
			ordered[#ordered + 1] = class
		end
	end

	for _, entry in ipairs(weaponCatalog()) do
		if LoadoutEditing[entry.class] and entry.class ~= LoadoutPrimary and not table.HasValue(ordered, entry.class) then
			ordered[#ordered + 1] = entry.class
		end
	end

	net.Start("AdminNeo_LoadoutSave")
		net.WriteString(util.TableToJSON({ group = SelectedLoadoutGroup, weapons = ordered }))
	net.SendToServer()

	if applyLive and Data.me and Data.me.group == SelectedLoadoutGroup then
		net.Start("AdminNeo_LoadoutApply")
			net.WriteString(util.TableToJSON(ordered))
		net.SendToServer()
	end

	if not silent then
		setStatus("Сохранение URS Loadout...")
	end
end

queueAutosave = function()
	timer.Create("AdminNeo_LoadoutAutosave", 1, 1, function()
		if SelectedLoadoutGroup and hasPerm("loadout") then
			saveLoadout(true, true)
		end
	end)
end

local function testLoadout()
	if not SelectedLoadoutGroup then
		setStatus("Сначала выберите группу", COL.bad)
		return
	end

	net.Start("AdminNeo_LoadoutTest")
		net.WriteString(SelectedLoadoutGroup)
	net.SendToServer()

	setStatus("Выдаю оружие из лоадаута " .. SelectedLoadoutGroup .. "...")
end

local function populateLoadoutCopyFrom()
	local combo = Refs.loadoutCopyFrom
	if not IsValid(combo) then return end

	combo:Clear()
	combo:SetValue("Группа...")

	for _, group in ipairs(Data.groups or {}) do
		if group.name ~= SelectedLoadoutGroup then
			combo:AddChoice(group.title or group.name, group.name)
		end
	end
end

local function buildLoadoutTab(parent)
	local width = parent:GetWide()
	local height = parent:GetTall()

	local list = vgui.Create("DListView", parent)
	list:SetPos(0, 0)
	list:SetSize(300, height - 44)
	list:AddColumn("Группа")
	list:AddColumn("Ур."):SetWidth(46)
	list:AddColumn("Ор."):SetWidth(46)
	list:SetMultiSelect(false)
	list.OnRowSelected = function(_, _, line)
		if SelectedLoadoutGroup ~= line.GroupName then
			SelectedLoadoutGroup = line.GroupName
			loadoutDraftFromData()
			rebuildLoadoutEditor()
		end
	end
	Refs.loadoutGroups = list

	local hint = vgui.Create("DLabel", parent)
	hint:SetPos(0, height - 38)
	hint:SetSize(300, 34)
	hint:SetWrap(true)
	hint:SetFont("DermaDefault")
	hint:SetText("URS Loadout: оружие по категориям аддонов. Клик по иконке — выбрать, первое в списке «В руки» — при спавне.")
	hint:SetTextColor(COL.dim)

	local editor = vgui.Create("DPanel", parent)
	editor:SetPos(312, 0)
	editor:SetSize(width - 312, height)
	editor.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, COL.card)
	end
	Refs.loadoutEditor = editor

	Refs.loadoutTitle = vgui.Create("DLabel", editor)
	Refs.loadoutTitle:SetPos(14, 10)
	Refs.loadoutTitle:SetSize(editor:GetWide() - 28, 20)
	Refs.loadoutTitle:SetFont("DermaDefaultBold")
	Refs.loadoutTitle:SetText("Выберите группу слева")
	Refs.loadoutTitle:SetTextColor(COL.accent)

	Refs.loadoutCount = vgui.Create("DLabel", editor)
	Refs.loadoutCount:SetPos(editor:GetWide() - 210, 10)
	Refs.loadoutCount:SetSize(196, 20)
	Refs.loadoutCount:SetFont("DermaDefault")
	Refs.loadoutCount:SetTextColor(COL.dim)
	Refs.loadoutCount:SetContentAlignment(6)
	Refs.loadoutCount:SetText("Выбрано: 0")

	local search = vgui.Create("DTextEntry", editor)
	search:SetPos(14, 36)
	search:SetSize(editor:GetWide() - 28, 26)
	search:SetPlaceholderText("Поиск: название, класс или категория...")
	search.OnValueChange = function(_, value)
		LoadoutFilter = string.lower(string.Trim(value or ""))

		if not Refs.loadoutTilesBuilt and Refs.buildLoadoutTiles then
			pcall(Refs.buildLoadoutTiles)
		end

		refreshLoadoutRows()
	end

	Refs.loadoutCats = vgui.Create("DScrollPanel", editor)
	Refs.loadoutCats:SetPos(14, 138)
	Refs.loadoutCats:SetSize(170, editor:GetTall() - 278)
	Refs.loadoutCats.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, Color(22, 25, 31))
	end

	local function addCategoryButton(key, label)
		local button = vgui.Create("DButton", Refs.loadoutCats)
		button:Dock(TOP)
		button:DockMargin(0, 0, 0, 2)
		button:SetTall(24)
		button:SetText("")
		button.Label = label
		button.Paint = function(self, w, h)
			local active = LoadoutCategoryFilter == key
			draw.RoundedBox(4, 0, 0, w, h, active and Color(COL.accent.r, COL.accent.g, COL.accent.b, 40) or (self:IsHovered() and COL.cardHover or Color(26, 30, 38)))
			local label = self.Label or ""

			while #label > 1 and surface.GetTextSize(label) > w - 14 do
				label = string.sub(label, 1, #label - 1)
			end

			draw.SimpleText(label, "DermaDefault", 8, h / 2, active and COL.text or COL.dim, 0, 1)
		end
		button.DoClick = function()
			LoadoutCategoryFilter = key
			refreshLoadoutRows()
		end
	end

	addCategoryButton("all", "Все")

	local seen = {}
	local cats = {}
	local ranks = {}

	for _, entry in ipairs(weaponCatalog()) do
		local name = entry.category or "Оружие"

		if not seen[name] then
			seen[name] = true
			cats[#cats + 1] = name
		end

		if HL2Weapons[entry.class] then
			ranks[name] = math.min(ranks[name] or 9, 2)
		elseif GModWeapons[entry.class] then
			ranks[name] = math.min(ranks[name] or 9, 3)
		end
	end

	table.sort(cats, function(a, b)
		local ra = ranks[a] or 4
		local rb = ranks[b] or 4

		if ra ~= rb then return ra < rb end

		return a < b
	end)

	addCategoryButton("Выбранное", "Выбранное")

	for _, name in ipairs(cats) do
		addCategoryButton(name, name)
	end

	Refs.loadoutScroll = vgui.Create("DScrollPanel", editor)
	Refs.loadoutScroll:SetPos(192, 138)
	Refs.loadoutScroll:SetSize(editor:GetWide() - 206, editor:GetTall() - 278)
	Refs.loadoutScroll.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, Color(22, 25, 31))
	end

	Refs.loadoutTilesBuilt = false
	Refs.loadoutGroupsTiles = nil
	Refs.buildLoadoutTiles = ensureLoadoutTiles

	local selectAll = makeFlatButton(editor, "Выбрать всё")
	selectAll:SetPos(14, 102)
	selectAll:SetSize(118, 28)
	selectAll.DoClick = function()
		for _, entry in ipairs(weaponCatalog()) do
			local hay = string.lower(entry.name .. " " .. entry.class .. " " .. tostring(entry.category))

			if LoadoutFilter == "" or string.find(hay, LoadoutFilter, 1, true) then
				LoadoutEditing[entry.class] = true
			end
		end

		rebuildLoadoutEditor()
		queueAutosave()
	end

	local clearAll = makeFlatButton(editor, "Снять всё")
	clearAll:SetPos(140, 102)
	clearAll:SetSize(118, 28)
	clearAll.DoClick = function()
		LoadoutEditing = {}
		LoadoutOrder = {}
		LoadoutPrimary = nil
		rebuildLoadoutEditor()
		queueAutosave()
	end

	local onlySelected = makeFlatButton(editor, "Только выбранные")
	onlySelected:SetPos(266, 102)
	onlySelected:SetSize(160, 28)
	onlySelected.DoClick = function(self)
		LoadoutOnlySelected = not LoadoutOnlySelected
		self:SetText(LoadoutOnlySelected and "Показывать все" or "Только выбранные")
		refreshLoadoutRows()
	end

	Refs.loadoutReplace = vgui.Create("DCheckBoxLabel", editor)
	Refs.loadoutReplace:SetPos(14, editor:GetTall() - 130)
	Refs.loadoutReplace:SetText("Перезаписывать оружие при спавне")
	pcall(function() Refs.loadoutReplace:SetTextColor(COL.text) end)
	Refs.loadoutReplace:SizeToContents()
	Refs.loadoutReplace.OnChange = function(_, value)
		if LoadoutReplaceUpdating then return end

		if not hasPerm("loadout") then
			setStatus("Нет права: loadout", COL.bad)
			return
		end

		net.Start("AdminNeo_LoadoutSettings")
			net.WriteBit(value and true or false)
		net.SendToServer()

		setStatus(value and "Замена оружия включена" or "Замена оружия выключена")
	end

	local primaryLabel = vgui.Create("DLabel", editor)
	primaryLabel:SetPos(14, editor:GetTall() - 106)
	primaryLabel:SetSize(110, 18)
	primaryLabel:SetText("В руки:")
	primaryLabel:SetTextColor(COL.dim)

	Refs.loadoutPrimary = vgui.Create("DComboBox", editor)
	Refs.loadoutPrimary:SetPos(14, editor:GetTall() - 80)
	Refs.loadoutPrimary:SetSize(editor:GetWide() - 28, 26)
	Refs.loadoutPrimary.OnSelect = function(self, index, value, data)
		if self.Updating then return end
		LoadoutPrimary = data
		queueAutosave()
	end

	local copyLabel = vgui.Create("DLabel", editor)
	copyLabel:SetPos(14, 68)
	copyLabel:SetSize(150, 16)
	copyLabel:SetText("Скопировать набор с группы:")
	copyLabel:SetTextColor(COL.dim)

	Refs.loadoutCopyFrom = vgui.Create("DComboBox", editor)
	Refs.loadoutCopyFrom:SetPos(170, 66)
	Refs.loadoutCopyFrom:SetSize(editor:GetWide() - 28 - 170 - 124, 26)
	Refs.loadoutCopyFrom:SetValue("Группа...")

	local copyBtn = makeFlatButton(editor, "Скопировать")
	copyBtn:SetPos(editor:GetWide() - 14 - 112, 66)
	copyBtn:SetSize(112, 26)
	copyBtn.DoClick = function()
		if not SelectedLoadoutGroup then
			setStatus("Сначала выберите группу", COL.bad)
			return
		end

		local _, sourceGroup = Refs.loadoutCopyFrom:GetSelected()
		local source = sourceGroup and Data.loadouts and Data.loadouts[sourceGroup]

		if not istable(source) or #source == 0 then
			setStatus("У выбранной группы ещё нет сохранённого набора", COL.bad)
			return
		end

		local known = {}

		for _, entry in ipairs(weaponCatalog()) do
			known[entry.class] = true
		end

		LoadoutEditing = {}
		local copied = 0

		for _, class in ipairs(source) do
			if known[class] then
				LoadoutEditing[class] = true
				copied = copied + 1
			end
		end

		LoadoutOrder = {}

		for _, class in ipairs(source) do
			if LoadoutEditing[class] then
				LoadoutOrder[#LoadoutOrder + 1] = class
			end
		end

		LoadoutPrimary = (source[1] and known[source[1]]) and source[1] or nil

		rebuildLoadoutEditor()
		queueAutosave()
		setStatus("Скопировано оружия: " .. copied)
	end

	populateLoadoutCopyFrom()

	Refs.loadoutSave = vgui.Create("DButton", editor)
	Refs.loadoutSave:SetPos(14, editor:GetTall() - 44)
	Refs.loadoutSave:SetSize(150, 28)
	Refs.loadoutSave:SetText("Сохранить")
	Refs.loadoutSave:SetTextColor(COL.text)
	Refs.loadoutSave.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or Color(40, 46, 58))
	end
	Refs.loadoutSave.DoClick = function()
		saveLoadout()
	end

	Refs.loadoutTest = makeFlatButton(editor, "Выдать мне")
	Refs.loadoutTest:SetPos(172, editor:GetTall() - 44)
	Refs.loadoutTest:SetSize(140, 28)
	Refs.loadoutTest.DoClick = testLoadout

	local reset = makeFlatButton(editor, "Сбросить всё")
	reset:SetPos(320, editor:GetTall() - 44)
	reset:SetSize(150, 28)
	reset.DoClick = function()
		LoadoutEditing = {}
		LoadoutPrimary = nil
		rebuildLoadoutEditor()
		setStatus("Отметки сняты — нажмите «Сохранить», чтобы очистить лоадаут")
	end

	rebuildLoadoutEditor()
end

refreshLoadout = function()
	local list = Refs.loadoutGroups
	if not IsValid(list) then return end

	list:Clear()

	local groups = {}

	for _, group in ipairs(Data.groups or {}) do
		groups[#groups + 1] = group
	end

	table.sort(groups, function(a, b)
		if (a.level or 0) ~= (b.level or 0) then
			return (a.level or 0) > (b.level or 0)
		end

		return string.lower(tostring(a.name)) < string.lower(tostring(b.name))
	end)

	local first = nil

	for _, group in ipairs(groups) do
		local entry = Data.loadouts and Data.loadouts[group.name]
		local count = istable(entry) and #entry or 0
		local line = list:AddLine(group.title or group.name, tostring(group.level or 0), count > 0 and tostring(count) or "—")
		line.GroupName = group.name

		if not first then
			first = line
		end
	end

	local target = nil

	for _, line in ipairs(list:GetLines()) do
		if line.GroupName == SelectedLoadoutGroup then
			target = line
			break
		end
	end

	if not target and first then
		SelectedLoadoutGroup = first.GroupName
		target = first
	end

	if target then
		pcall(list.SelectItem, list, target)
	end

	if not timer.Exists("AdminNeo_LoadoutAutosave") then
		loadoutDraftFromData()
	end

	rebuildLoadoutEditor()
	populateLoadoutCopyFrom()
end

local AdminBaseGroupsDraft = {}
local AdminBaseGroupsBuilding = false

local function adminBaseGroupsList()
	local list = {}

	for _, group in ipairs(Data.groups or {}) do
		if AdminBaseGroupsDraft[group.name] then
			list[#list + 1] = group.name
		end
	end

	return list
end

local function sendAdminBaseSave(usePos, enabled, withGroups)
	local payload = {
		usePos = usePos and true or false,
		enabled = enabled ~= false,
	}

	if withGroups then
		payload.groups = adminBaseGroupsList()
	end

	net.Start("AdminNeo_AdminBaseSave")
		net.WriteString(util.TableToJSON(payload))
	net.SendToServer()

	setStatus("Сохранение админ-базы...")
end

local function adminBaseAllowed(base)
	if hasPerm("abase") then return true end

	local groupName = Data.me and Data.me.group
	if not groupName then return false end

	for _, name in ipairs((base and base.groups) or {}) do
		if name == groupName then return true end
	end

	return false
end

local function buildAdminBaseTab(parent)
	local width = parent:GetWide()

	local header = vgui.Create("DLabel", parent)
	header:SetPos(0, 0)
	header:SetSize(width, 20)
	header:SetFont("DermaDefaultBold")
	header:SetText("Админ-база")
	header:SetTextColor(COL.accent)

	Refs.adminBaseStatus = vgui.Create("DLabel", parent)
	Refs.adminBaseStatus:SetPos(0, 26)
	Refs.adminBaseStatus:SetSize(width, 20)
	Refs.adminBaseStatus:SetFont("DermaDefaultBold")
	Refs.adminBaseStatus:SetText("...")
	Refs.adminBaseStatus:SetTextColor(COL.text)

	Refs.adminBaseInfo = vgui.Create("DLabel", parent)
	Refs.adminBaseInfo:SetPos(0, 50)
	Refs.adminBaseInfo:SetSize(width - 10, 36)
	Refs.adminBaseInfo:SetWrap(true)
	Refs.adminBaseInfo:SetFont("DermaDefault")
	Refs.adminBaseInfo:SetText("")
	Refs.adminBaseInfo:SetTextColor(COL.dim)

	Refs.adminBaseEnabled = vgui.Create("DCheckBoxLabel", parent)
	Refs.adminBaseEnabled:SetPos(0, 94)
	Refs.adminBaseEnabled:SetText("База включена")
	pcall(function() Refs.adminBaseEnabled:SetTextColor(COL.text) end)
	Refs.adminBaseEnabled:SizeToContents()
	Refs.adminBaseEnabled.OnChange = function(_, value)
		sendAdminBaseSave(false, value)
	end

	Refs.adminBaseSpawn = makeFlatButton(parent, "На спавн")
	Refs.adminBaseSpawn:SetPos(width - 320, 94)
	Refs.adminBaseSpawn:SetSize(146, 28)
	Refs.adminBaseSpawn.DoClick = function()
		net.Start("AdminNeo_AdminBaseSpawn")
		net.SendToServer()
		setStatus("Телепорт на спавн...")
	end

	Refs.adminBaseReturn = makeFlatButton(parent, "Обратно")
	Refs.adminBaseReturn:SetPos(width - 160, 94)
	Refs.adminBaseReturn:SetSize(146, 28)
	Refs.adminBaseReturn.DoClick = function()
		net.Start("AdminNeo_AdminBaseReturn")
		net.SendToServer()
		setStatus("Возврат на прошлую позицию...")
	end

	Refs.adminBaseSave = makeFlatButton(parent, "Сохранить мою позицию")
	Refs.adminBaseSave:SetPos(0, 128)
	Refs.adminBaseSave:SetSize(220, 28)
	Refs.adminBaseSave.DoClick = function()
		sendAdminBaseSave(true, true)
	end

	Refs.adminBaseGoto = makeFlatButton(parent, "Телепорт на базу")
	Refs.adminBaseGoto:SetPos(232, 128)
	Refs.adminBaseGoto:SetSize(190, 28)
	Refs.adminBaseGoto.DoClick = function()
		net.Start("AdminNeo_AdminBaseGoto")
		net.SendToServer()
		setStatus("Телепорт на админ-базу...")
	end

	Refs.adminBaseClear = makeFlatButton(parent, "Очистить", COL.bad)
	Refs.adminBaseClear:SetPos(434, 128)
	Refs.adminBaseClear:SetSize(110, 28)
	Refs.adminBaseClear.DoClick = function()
		net.Start("AdminNeo_AdminBaseClear")
		net.SendToServer()
		setStatus("Очистка админ-базы...")
	end

	local accessLabel = vgui.Create("DLabel", parent)
	accessLabel:SetPos(0, 176)
	accessLabel:SetSize(width, 18)
	accessLabel:SetFont("DermaDefaultBold")
	accessLabel:SetText("Доступ: админы с правом abase + отмеченные группы")
	accessLabel:SetTextColor(COL.accent)

	Refs.adminBaseGroups = vgui.Create("DScrollPanel", parent)
	Refs.adminBaseGroups:SetPos(0, 200)
	Refs.adminBaseGroups:SetSize(math.min(width, 440), parent:GetTall() - 206)
	Refs.adminBaseGroups.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, Color(22, 25, 31))
	end
end

refreshAdminBase = function()
	if not IsValid(Refs.adminBaseStatus) then return end

	local base = Data.adminBase or {}
	local enabled = base.enabled ~= false
	local pos = base.pos
	local groups = base.groups or {}
	local editable = hasPerm("abaseset")
	local allowed = adminBaseAllowed(base)

	AdminBaseGroupsDraft = {}

	for _, name in ipairs(groups) do
		AdminBaseGroupsDraft[name] = true
	end

	if pos then
		Refs.adminBaseStatus:SetText(string.format("%s  |  %.0f %.0f %.0f  |  %s", (base.map ~= "" and base.map) or "карта не указана", pos[1], pos[2], pos[3], enabled and "включена" or "выключена"))
	else
		Refs.adminBaseStatus:SetText("Админ-база не настроена")
	end

	if IsValid(Refs.adminBaseInfo) then
		Refs.adminBaseInfo:SetText("Телепорт: !abase или кнопка ниже. Сохранить позицию: !abaseset. Доступ по праву abase и/или выбранным группам.")
	end

	if IsValid(Refs.adminBaseEnabled) then
		Refs.adminBaseEnabled.OnChange = nil
		Refs.adminBaseEnabled:SetChecked(enabled)
		pcall(function() Refs.adminBaseEnabled:SetEnabled(editable) end)
		Refs.adminBaseEnabled.OnChange = function(_, value)
			sendAdminBaseSave(false, value)
		end
	end

	if IsValid(Refs.adminBaseSave) then Refs.adminBaseSave:SetEnabled(editable) end
	if IsValid(Refs.adminBaseClear) then Refs.adminBaseClear:SetEnabled(editable and pos ~= nil) end
	if IsValid(Refs.adminBaseGoto) then Refs.adminBaseGoto:SetEnabled(allowed and enabled and pos ~= nil) end

	if not IsValid(Refs.adminBaseGroups) then return end

	local canvas = Refs.adminBaseGroups:GetCanvas()
	canvas:Clear()

	local rowWidth = Refs.adminBaseGroups:GetWide() - 16
	local y = 0

	AdminBaseGroupsBuilding = true

	for _, group in ipairs(Data.groups or {}) do
		local row = vgui.Create("DPanel", canvas)
		row:SetPos(0, y)
		row:SetSize(rowWidth, 22)
		row.Paint = function() end
		row:SetPaintBackground(false)

		local box = vgui.Create("DCheckBox", row)
		box:SetPos(2, 3)
		box:SetValue(AdminBaseGroupsDraft[group.name] == true)
		box:SetEnabled(editable)

		local label = vgui.Create("DLabel", row)
		label:SetPos(26, 3)
		label:SetSize(rowWidth - 30, 18)
		label:SetText(string.format("%s (%s)", group.title or group.name, group.name))
		label:SetTextColor(COL.text)
		label:SetMouseInputEnabled(false)

		box.OnChange = function(_, value)
			if AdminBaseGroupsBuilding then return end

			AdminBaseGroupsDraft[group.name] = value and true or nil
			sendAdminBaseSave(false, (Data.adminBase and Data.adminBase.enabled) ~= false, true)
		end

		y = y + 24
	end

	AdminBaseGroupsBuilding = false

	canvas:SetSize(rowWidth, math.max(y, Refs.adminBaseGroups:GetTall()))
end

local function buildJailTab(parent)
	local width = parent:GetWide()

	local header = vgui.Create("DLabel", parent)
	header:SetPos(0, 0)
	header:SetSize(width, 20)
	header:SetFont("DermaDefaultBold")
	header:SetText("Заключённые")
	header:SetTextColor(COL.accent)

	Refs.jailInfo = vgui.Create("DLabel", parent)
	Refs.jailInfo:SetPos(0, 24)
	Refs.jailInfo:SetSize(width, 18)
	Refs.jailInfo:SetFont("DermaDefault")
	Refs.jailInfo:SetTextColor(COL.dim)
	Refs.jailInfo:SetText("")

	local list = vgui.Create("DListView", parent)
	list:SetPos(0, 48)
	list:SetSize(width, parent:GetTall() - 96)
	list:AddColumn("Игрок")
	list:AddColumn("SteamID"):SetWidth(190)
	list:AddColumn("Посадил"):SetWidth(180)
	list:AddColumn("Группа"):SetWidth(130)
	list:AddColumn("Осталось"):SetWidth(120)
	list:SetMultiSelect(false)
	Refs.jailList = list

	local selected = nil

	list.OnRowSelected = function(_, _, line)
		selected = line.SteamID
	end

	local release = makeFlatButton(parent, "Освободить выбранного", COL.bad)
	release:SetPos(0, parent:GetTall() - 38)
	release:SetSize(240, 28)
	release.DoClick = function()
		if not selected then
			setStatus("Выберите заключённого", COL.bad)
			return
		end

		net.Start("AdminNeo_JailRelease")
			net.WriteString(selected)
		net.SendToServer()

		setStatus("Освобождаю игрока...")
	end
	Refs.jailRelease = release
end

refreshJail = function()
	local list = Refs.jailList
	if not IsValid(list) then return end

	list:Clear()

	local count = 0

	for _, entry in ipairs(Data.jailed or {}) do
		local untilText = "бессрочно"

		if (entry.untilTime or 0) > 0 then
			local left = entry.untilTime - os.time()

			if left > 0 then
				untilText = string.format("%d:%02d", math.floor(left / 60), left % 60)
			else
				untilText = "истекает"
			end
		end

		local line = list:AddLine(entry.name or "?", entry.steamid or "", entry.admin or "?", entry.group or "", untilText)
		line.SteamID = entry.steamid
		count = count + 1
	end

	if IsValid(Refs.jailInfo) then
		Refs.jailInfo:SetText(count > 0 and ("Заключённых: " .. count) or "Заключённых нет.")
	end
end

local function makeNavButton(parent, key, title)
	local button = vgui.Create("DButton", parent)
	button:SetSize(162, 38)
	button:SetText("")
	button.Key = key
	button.Title = title
	button.Count = ""
	button.KeepPaint = true

	button.Paint = function(self, w, h)
		local active = CurrentTab == key
		local hovered = self:IsHovered()
		local background = active and Color(34, 44, 61) or (hovered and Color(24, 29, 38) or Color(17, 20, 27))

		draw.RoundedBox(8, 0, 0, w, h, background)

		if active then
			draw.RoundedBox(8, 0, 0, w, h, Color(COL.accent.r, COL.accent.g, COL.accent.b, 20))
			draw.RoundedBox(3, 0, 9, 4, h - 18, COL.accent)
		elseif hovered then
			draw.RoundedBox(3, 0, 13, 2, h - 26, Color(COL.accent.r, COL.accent.g, COL.accent.b, 110))
		end

		draw.SimpleText(self.Title, "DermaDefaultBold", 16, h / 2, active and COL.text or COL.dim, 0, 1)

		if self.Count ~= "" then
			local textW = surface.GetTextSize(self.Count) + 14
			draw.RoundedBox(8, w - textW - 8, h / 2 - 9, textW, 18, Color(COL.accent.r, COL.accent.g, COL.accent.b, active and 60 or 22))
			draw.SimpleText(self.Count, "DermaDefault", w - 15, h / 2, active and COL.accent or COL.dim, 2, 1)
		end
	end

	button.DoClick = function()
		CurrentTab = key

		if Refs.ensureTab then
			Refs.ensureTab(key)
		end

		for name, container in pairs(Tabs) do
			if IsValid(container) then
				container:SetVisible(name == key)
			end
		end

		if key == "loadout" and Refs.buildLoadoutTiles then
			local builder = Refs.buildLoadoutTiles

			timer.Simple(0, function()
				if not IsValid(Frame) or Refs.buildLoadoutTiles ~= builder then return end

				local ok, err = pcall(builder)

				if not ok then
					MsgN("[AdminNeo] URS Loadout: " .. tostring(err))
				end
			end)
		end
	end

	return button
end

local function buildFrame()
	if IsValid(Frame) then Frame:Remove() end

	Tabs = {}
	Refs = {}

	Frame = vgui.Create("DFrame")

	local screenW, screenH = ScrW(), ScrH()
	local frameW = math.Clamp(ClientSettings.width or 1120, 760, math.max(760, screenW - 40))
	local frameH = math.Clamp(ClientSettings.height or 720, 620, math.max(620, screenH - 40))

	Frame:SetSize(frameW, frameH)

	if ClientSettings.x and ClientSettings.y then
		Frame:SetPos(
			math.Clamp(ClientSettings.x, 0, math.max(0, screenW - frameW)),
			math.Clamp(ClientSettings.y, 0, math.max(0, screenH - frameH))
		)
	else
		Frame:Center()
	end

	Frame.OnRemove = function(self)
		ClientSettings.width = self:GetWide()
		ClientSettings.height = self:GetTall()
		ClientSettings.x = self.x
		ClientSettings.y = self.y
		saveClientSettings()
	end
	Frame:SetTitle("")
	Frame:ShowCloseButton(true)
	Frame:MakePopup()
	pcall(function() Frame:SetBackgroundBlur(true) end)

	if IsValid(Frame.btnClose) then
		Frame.btnClose.KeepPaint = true
	end
	Frame.Paint = function(self, w, h)
		draw.RoundedBox(10, 0, 0, w, h, COL.bg)

		surface.SetDrawColor(COL.header.r, COL.header.g, COL.header.b, 240)
		surface.DrawRect(0, 0, w, 58)

		for i = 0, 11 do
			local t = i / 11
			surface.SetDrawColor(
				COL.sidebar.r + (COL.bg.r - COL.sidebar.r) * t,
				COL.sidebar.g + (COL.bg.g - COL.sidebar.g) * t,
				COL.sidebar.b + (COL.bg.b - COL.sidebar.b) * t,
				255
			)
			surface.DrawRect(0, 58 + i * ((h - 58) / 12), 186, (h - 58) / 12 + 1)
		end

		surface.SetDrawColor(COL.accent.r, COL.accent.g, COL.accent.b, 200)
		surface.DrawRect(0, 57, w, 1)

		surface.SetDrawColor(COL.accent.r, COL.accent.g, COL.accent.b, 26)
		surface.DrawRect(0, 0, w, 3)

		surface.SetDrawColor(COL.line.r, COL.line.g, COL.line.b, 120)
		surface.DrawRect(186, 58, 1, h - 58)

		draw.RoundedBox(8, 194, 65, w - 206, h - 65 - 40, Color(18, 21, 28, 140))
	end

	local title = vgui.Create("DLabel", Frame)
	title:SetPos(18, 11)
	title:SetFont("DermaLarge")
	title:SetText("AdminNeo")
	title:SetTextColor(COL.accent)
	title:SizeToContents()

	local subtitle = vgui.Create("DLabel", Frame)
	subtitle:SetPos(18, 34)
	subtitle:SetFont("DermaDefault")
	subtitle:SetText("панель администратора")
	subtitle:SetTextColor(COL.dim)
	subtitle:SizeToContents()

	local version = vgui.Create("DLabel", Frame)
	version:SetPos(18 + title:GetWide() + 6, 17)
	version:SetFont("DermaDefaultBold")
	version:SetText("v" .. tostring(AdminNeo.Version or ""))
	version:SetTextColor(Color(122, 132, 150))
	version:SizeToContents()

	Refs.me = vgui.Create("DLabel", Frame)
	Refs.me:SetPos(200, 20)
	Refs.me:SetFont("DermaDefault")
	Refs.me:SetText("...")
	Refs.me:SetTextColor(COL.dim)
	Refs.me:SetSize(700, 18)

	local sidebar = vgui.Create("DPanel", Frame)
	sidebar:SetPos(12, 70)
	sidebar:SetSize(162, frameH - 82)
	sidebar.Paint = function() end
	sidebar:SetPaintBackground(false)

	local navItems = {
		{ key = "players", title = "Игроки" },
		{ key = "groups", title = "Группы", perm = "groups" },
		{ key = "teams", title = "Команды" },
		{ key = "loadout", title = "URS Loadout", perm = "loadout" },
		{ key = "adminbase", title = "Админ-база", perm = "abase" },
		{ key = "jail", title = "Заключённые", perm = "jail" },
		{ key = "settings", title = "Песочница", perm = "settings" },
		{ key = "motd", title = "MOTD", perm = "motd" },
		{ key = "cleanup", title = "Очистка", perm = "cleanup" },
		{ key = "user", title = "Пользователь", perm = "userallow" },
		{ key = "logs", title = "Журнал", perm = "logs" },
		{ key = "bans", title = "Баны", perm = "bans" },
		{ key = "server", title = "Сервер", perm = "settings" },
		{ key = "darkrp", title = "DarkRP", perm = "darkrp", darkrpOnly = true },
	}

	local navIndex = 0

	for _, item in ipairs(navItems) do
		if (not item.perm or hasPerm(item.perm)) and (not item.darkrpOnly or DarkRP ~= nil) then
			navIndex = navIndex + 1
			Nav[item.key] = makeNavButton(sidebar, item.key, item.title)
			Nav[item.key]:SetPos(0, (navIndex - 1) * 44)
		end
	end

	local content = vgui.Create("DPanel", Frame)
	content:SetPos(198, 70)
	content:SetSize(frameW - 212, frameH - 70 - 44)
	content.Paint = function() end
	content:SetPaintBackground(false)
	Refs.content = content

	StatusLabel = vgui.Create("DLabel", Frame)
	StatusLabel:SetPos(198, frameH - 32)
	StatusLabel:SetSize(700, 20)
	StatusLabel:SetFont("DermaDefault")
	StatusLabel:SetTextColor(COL.dim)
	StatusLabel:SetText("Загрузка...")

	local refresh = vgui.Create("DButton", Frame)
	refresh:SetPos(frameW - 116, frameH - 36)
	refresh:SetSize(86, 26)
	refresh:SetText("Обновить")
	refresh:SetTextColor(COL.text)
	refresh.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or COL.card)
	end
	refresh.DoClick = function()
		net.Start("AdminNeo_MenuRequest")
		net.SendToServer()
		setStatus("Обновление...")
	end

	local builders = {
		players = buildPlayersTab,
		groups = buildGroupsTab,
		teams = buildTeamsTab,
		loadout = buildLoadoutTab,
		adminbase = buildAdminBaseTab,
		jail = buildJailTab,
		settings = buildSettingsTab,
		motd = buildMotdTab,
		cleanup = buildCleanupTab,
		user = buildUserTab,
		logs = buildLogsTab,
		bans = buildBansTab,
		server = buildServerTab,
		darkrp = buildDarkRPTab,
	}

	local tabRefresh = {
		players = function() refreshPlayers(); refreshCard() end,
		groups = function() refreshGroups() end,
		teams = function() refreshTeams() end,
		loadout = function() refreshLoadout() end,
		adminbase = function() refreshAdminBase() end,
		settings = function() refreshSettings() end,
		motd = function() refreshMotd() end,
		cleanup = function() refreshCleanup() end,
		user = function() refreshUser() end,
		logs = function() refreshLogs() end,
		bans = function() refreshBans() end,
		server = function() end,
		darkrp = function() refreshDarkRP() end,
	}

	Refs.ensureTab = function(key)
		if IsValid(Tabs[key]) then return Tabs[key] end

		Tabs[key] = nil

		local builder = builders[key]
		if not builder then return nil end

		local tab = vgui.Create("DPanel", content)
		tab:SetPos(0, 0)
		tab:SetSize(content:GetWide(), content:GetTall())
		tab.Paint = function() end
		tab:SetPaintBackground(false)
		tab:SetVisible(false)
		Tabs[key] = tab

		local ok, err = pcall(builder, tab)

		if not ok then
			MsgN("[AdminNeo] Ошибка вкладки " .. tostring(key) .. ": " .. tostring(err))
		end

		if AdminNeo.Theme then
			pcall(AdminNeo.Theme.Apply, tab)
		end

		local refresh = tabRefresh[key]

		if refresh then
			pcall(refresh)
		end

		return tab
	end

	CurrentTab = "players"
	Refs.ensureTab("players")

	for name, container in pairs(Tabs) do
		if IsValid(container) then
			container:SetVisible(name == CurrentTab)
		end
	end

	refreshAll()

	timer.Simple(0, function()
		if IsValid(Frame) and AdminNeo.Theme then
			pcall(AdminNeo.Theme.Apply, Frame)
		end
	end)
end

local F4Pending = false

local function menuAllowed()
	if not Data.me then return false end
	if (Data.me.level or 0) >= 1 then return true end

	for _ in pairs(Data.me.perms or {}) do
		return true
	end

	return false
end

function AdminNeo.OpenMenu()
	net.Start("AdminNeo_MenuRequest")
	net.SendToServer()

	if IsValid(Frame) then
		Frame:MakePopup()
		return
	end

	if menuAllowed() then
		buildFrame()
	else
		F4Pending = true
	end
end

net.Receive("AdminNeo_OpenMenu", function()
	AdminNeo.OpenMenu()
end)

net.Receive("AdminNeo_MenuData", function()
	local raw = net.ReadString()
	local decoded = util.JSONToTable(raw or "")

	if not istable(decoded) then return end

	Data = decoded
	Data.players = Data.players or {}
	Data.groups = Data.groups or {}
	Data.bans = Data.bans or {}
	Data.logs = Data.logs or {}
	Data.teams = Data.teams or {}
	Data.teamDefaults = Data.teamDefaults or {}
	Data.teamKeys = Data.teamKeys or {}
	Data.allPerms = Data.allPerms or {}
	Data.permCatalog = Data.permCatalog or {}
	Data.serverSettings = Data.serverSettings or {}
	Data.motd = Data.motd or {}
	Data.cleanup = Data.cleanup or {}
	Data.prefs = Data.prefs or {}
	Data.loadouts = Data.loadouts or {}
	Data.adminBase = Data.adminBase or {}
	Data.jailed = Data.jailed or {}

	if Data.loadoutReplace == nil then
		Data.loadoutReplace = true
	end
	Data.me = Data.me or { perms = {} }

	if F4Pending then
		F4Pending = false

		if menuAllowed() then
			if IsValid(Frame) then
				Frame:MakePopup()
			else
				buildFrame()
			end
		else
			chat.AddText(Color(255, 96, 96), "[AdminNeo] Нет доступа к меню.")
		end
	end

	if IsValid(Frame) then
		refreshAll()
	else
		refreshHeader()
	end
end)

concommand.Add("adminneo_menu", function()
	AdminNeo.OpenMenu()
end)

timer.Create("AdminNeo_MenuRefresh", 5, 0, function()
	if not IsValid(Frame) then return end

	net.Start("AdminNeo_MenuRequest")
	net.SendToServer()
end)
local PaletteEntries = {
	{ key = "players", title = "Игроки" },
	{ key = "groups", title = "Группы", perm = "groups" },
	{ key = "teams", title = "Команды" },
	{ key = "loadout", title = "URS Loadout", perm = "loadout" },
	{ key = "adminbase", title = "Админ-база", perm = "abase" },
	{ key = "jail", title = "Джейл", perm = "jail" },
	{ key = "logs", title = "Журнал", perm = "logs" },
	{ key = "bans", title = "Баны", perm = "bans" },
	{ key = "settings", title = "Настройки", perm = "settings" },
	{ key = "motd", title = "MOTD", perm = "motd" },
	{ key = "cleanup", title = "Очистка карты", perm = "cleanup" },
	{ key = "user", title = "Пользователи", perm = "userallow" },
	{ key = "server", title = "Сервер", perm = "settings" },
	{ key = "darkrp", title = "DarkRP", perm = "darkrp", darkrpOnly = true },
}

local function switchToTab(key)
	if not IsValid(Frame) then return end

	CurrentTab = key

	if Refs.ensureTab then
		Refs.ensureTab(key)
	end

	for name, container in pairs(Tabs) do
		container:SetVisible(name == key)
	end

	if key == "loadout" and Refs.buildLoadoutTiles then
		local builder = Refs.buildLoadoutTiles

		timer.Simple(0, function()
			if not IsValid(Frame) or Refs.buildLoadoutTiles ~= builder then return end

			pcall(builder)
		end)
	end
end

local PaletteFrame = nil

local function buildPalette()
	if IsValid(PaletteFrame) then PaletteFrame:Remove() end

	PaletteFrame = vgui.Create("DFrame")
	PaletteFrame:SetSize(420, 380)
	PaletteFrame:Center()
	PaletteFrame:SetTitle("Поиск по меню (Ctrl+F)")
	PaletteFrame:MakePopup()

	local search = vgui.Create("DTextEntry", PaletteFrame)
	search:Dock(TOP)
	search:SetTall(30)
	search:SetPlaceholderText("Вкладка...")

	local scroll = vgui.Create("DScrollPanel", PaletteFrame)
	scroll:Dock(FILL)

	local function fill(filter)
		scroll:Clear()

		filter = string.lower(filter or "")

		for _, entry in ipairs(PaletteEntries) do
			if (not entry.perm or hasPerm(entry.perm)) and (not entry.darkrpOnly or DarkRP ~= nil) and (filter == "" or string.find(string.lower(entry.title), filter, 1, true)) then
				local button = vgui.Create("DButton", scroll)
				button:Dock(TOP)
				button:SetTall(28)
				button:SetText(entry.title)
				button:SetTextColor(COL.text)
				button.Paint = function(self, w, h)
					draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.cardHover or Color(30, 34, 42))
				end
				button.DoClick = function()
					switchToTab(entry.key)

					if IsValid(PaletteFrame) then
						PaletteFrame:Close()
					end
				end
			end
		end
	end

	search.OnValueChange = function(_, value)
		fill(value)
	end

	fill("")
	search:RequestFocus()
end

hook.Add("PlayerButtonDown", "AdminNeo_Palette", function(_, button)
	if button ~= KEY_F then return end
	if not input.IsKeyDown(KEY_LCONTROL) then return end
	if not IsValid(Frame) or not Frame:IsVisible() then return end

	if IsValid(PaletteFrame) then
		PaletteFrame:Close()
	else
		buildPalette()
	end
end)
local function hotkeyIsDown(key)
	if not key or key <= 0 then return false end

	local first = MOUSE_FIRST or 107
	local last = MOUSE_LAST or 115

	if key >= first and key <= last then
		return input.IsMouseDown(key)
	end

	return input.IsKeyDown(key)
end

local function hotkeyBlocked()
	local focus = vgui.GetKeyboardFocus()

	if IsValid(focus) then
		if focus.AllowInput then return true end

		local class = isfunction(focus.GetClassName) and focus:GetClassName() or ""

		if class == "DTextEntry" or class == "DComboBox" or class == "DNumberWang" or class == "DAlphaBar" then
			return true
		end
	end

	if isfunction(gui.IsConsoleVisible) and gui.IsConsoleVisible() then return true end

	return false
end

local function toggleAdminMenu()
	if IsValid(Frame) and Frame:IsVisible() then
		Frame:Close()
		return
	end

	if menuAllowed() then
		AdminNeo.OpenMenu()

		timer.Simple(0, function()
			if IsValid(g_SpawnMenu) then
				pcall(g_SpawnMenu.Close, g_SpawnMenu)
			end
		end)
	else
		F4Pending = true
		net.Start("AdminNeo_MenuRequest")
		net.SendToServer()
	end
end

local function captureHotkey(code)
	AwaitKey = false
	HotkeySuppress = true
	HotkeyDown = true
	ClientSettings.openKey = code
	saveClientSettings()
	updateOpenKeyButton()

	if IsValid(Refs.openKeyButton) then
		pcall(Refs.openKeyButton.KillFocus, Refs.openKeyButton)
	end
end

hook.Add("Think", "AdminNeo_OpenKey", function()
	if AwaitKey then
		if AwaitKeyRelease then
			if input.IsMouseDown(MOUSE_LEFT) then return end
			AwaitKeyRelease = false
		end

		for code = 1, 255 do
			if input.IsKeyDown(code) then
				captureHotkey(code)
				return
			end
		end

		for code = (MOUSE_FIRST or 107), (MOUSE_LAST or 115) do
			if input.IsMouseDown(code) then
				captureHotkey(code)
				return
			end
		end

		return
	end

	local key = tonumber(ClientSettings.openKey) or 0
	local down = hotkeyIsDown(key)

	if down then
		if not HotkeyDown and not HotkeySuppress and not hotkeyBlocked() then
			toggleAdminMenu()
		end

		HotkeyDown = true
	else
		HotkeyDown = false
		HotkeySuppress = false
	end
end)
