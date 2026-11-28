-- ======================================================================
--  AdminNeo — ядро клиента
--  Тема интерфейса, сетевые уведомления, эффекты и таблица команд.
--
--  Разделы: cl_theme, cl_net, cl_effects, cl_teams
-- ======================================================================

-- --------------------------------------------------------------------
--  cl_theme.lua — палитра и шрифты меню
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local T = {}
AdminNeo.Theme = T

T.Colors = {
	base = Color(12, 14, 20),
	baseAlt = Color(16, 19, 26),
	panel = Color(24, 28, 37),
	panelAlt = Color(30, 35, 46),
	card = Color(31, 36, 47),
	cardHover = Color(42, 50, 66),
	input = Color(19, 23, 31),
	line = Color(44, 51, 65),
	text = Color(232, 238, 246),
	sub = Color(148, 158, 175),
	accent = Color(96, 190, 255),
	accent2 = Color(158, 126, 255),
	ok = Color(110, 222, 150),
	bad = Color(255, 112, 122),
}

local C = T.Colors
T.colors = C

local function readable(color)
	if not color then return C.text end
	if (color.r + color.g + color.b) < 200 then return C.text end
	return color
end

local function fitButtonText(text, font, maxWidth)
	surface.SetFont(font)

	if maxWidth <= 0 or surface.GetTextSize(text) <= maxWidth then return text end

	local low, high, best = 1, #text, ""

	while low <= high do
		local middle = math.floor((low + high) / 2)
		local candidate = string.sub(text, 1, middle) .. "..."

		if surface.GetTextSize(candidate) <= maxWidth then
			best = candidate
			low = middle + 1
		else
			high = middle - 1
		end
	end

	if best == "" then return text end

	return best
end

local function drawButtonText(button, w, h)
	local text = button.AdminNeoText or ""
	if text == "" then return end

	local enabled = button:IsEnabled()
	local font = button.Font or button.AdminNeoFont or "DermaDefaultBold"

	text = fitButtonText(text, font, w - 8)
	if text == "" then return end

	draw.SimpleText(text, font, w / 2, h / 2, enabled and readable(button:GetTextColor()) or Color(150, 158, 172), 1, 1)
end

local function drawButtonBackground(button, w, h)
	local enabled = button:IsEnabled()
	local hovered = enabled and button:IsHovered()
	local down = enabled and button:IsDown()
	local bg = down and Color(54, 68, 92) or (hovered and Color(44, 54, 72) or Color(33, 39, 52))

	if not enabled then
		bg = Color(27, 31, 39)
	end

	draw.RoundedBox(6, 0, 0, w, h, bg)

	if hovered then
		draw.RoundedBox(6, 0, 0, w, h, Color(C.accent.r, C.accent.g, C.accent.b, 22))
		surface.SetDrawColor(C.accent.r, C.accent.g, C.accent.b, 160)
		surface.DrawRect(0, h - 2, w, 2)
	end
end

function T.StyleButton(button)
	local originalPaint
	local ok, paint = pcall(function() return button.Paint end)

	if ok and isfunction(paint) then
		local classTable = button.ClassName and vgui.GetControlTable(button.ClassName)

		if not classTable or classTable.Paint ~= paint then
			originalPaint = paint
		end
	end

	local hasCustomPaint = originalPaint ~= nil
	local originalSetText = button.SetText

	button.AdminNeoText = button:GetText() or ""
	button.AdminNeoFont = button.Font or "DermaDefaultBold"

	button.SetText = function(self, text)
		self.AdminNeoText = tostring(text or "")
		originalSetText(self, "")
	end

	originalSetText(button, "")

	button.Paint = function(self, w, h)
		if hasCustomPaint then
			if originalPaint then originalPaint(self, w, h) end
		else
			drawButtonBackground(self, w, h)
		end

		drawButtonText(self, w, h)
	end
end

function T.StyleEntry(entry)
	local original = entry.Paint

	pcall(function() entry:SetPaintBackground(false) end)
	pcall(function() entry:SetTextColor(C.text) end)
	pcall(function() entry:SetHighlightColor(Color(C.accent.r, C.accent.g, C.accent.b, 80)) end)
	pcall(function() entry:SetCursorColor(C.accent) end)

	entry.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, C.input)

		if original then
			original(self, w, h)
		elseif isfunction(self.DrawTextEntryText) then
			self:DrawTextEntryText(self:GetTextColor() or C.text, self:GetHighlightColor() or C.accent, self:GetCursorColor() or C.accent)
		end

		local focus = false
		pcall(function() focus = self:IsEditing() end)

		surface.SetDrawColor(
			focus and C.accent.r or C.line.r,
			focus and C.accent.g or C.line.g,
			focus and C.accent.b or C.line.b,
			focus and 210 or 150
		)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
end

function T.StyleList(list)
	pcall(function() list:SetAlternateRowBackground(true) end)
	pcall(function() list:SetHeaderHeight(30) end)
	pcall(function() list:SetRowHeight(24) end)

	local header = list:GetHeader()

	if IsValid(header) then
		header.Paint = function(self, w, h)
			draw.RoundedBox(6, 0, 0, w, h, C.panelAlt)

			surface.SetDrawColor(C.accent.r, C.accent.g, C.accent.b, 180)
			surface.DrawRect(0, h - 2, w, 2)
		end

		for _, column in ipairs(header.Columns or {}) do
			pcall(function() column:SetTextColor(C.sub) end)
		end
	end
end

function T.StyleScroll(scroll)
	local bar = scroll:GetVBar()

	if not IsValid(bar) then return end

	bar:SetWide(7)
	bar.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(20, 24, 31, 180))
	end

	for _, name in ipairs({ "btnUp", "btnDown", "btnGrip" }) do
		local part = bar[name]

		if IsValid(part) then
			part.NoTheme = true
			part:SetWide(7)
		end
	end

	local grip = bar.btnGrip

	if IsValid(grip) then
		grip.Paint = function(self, w, h)
			draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and C.accent or Color(70, 80, 98))
		end
	end
end

function T.StyleOne(panel)
	if not IsValid(panel) then return end
	if panel.NoTheme or panel.KeepPaint then return end
	if panel.AdminNeoThemed then return end

	local class = panel.ClassName

	panel.AdminNeoThemed = true

	if class == "DButton" then
		T.StyleButton(panel)
	elseif class == "DTextEntry" then
		T.StyleEntry(panel)
	elseif class == "DListView" then
		T.StyleList(panel)
	elseif class == "DScrollPanel" then
		T.StyleScroll(panel)
	end
end

function T.Apply(root)
	if not IsValid(root) then return end

	local function walk(panel)
		for _, child in ipairs(panel:GetChildren()) do
			T.StyleOne(child)
			walk(child)
		end
	end

	walk(root)
end

-- --------------------------------------------------------------------
--  cl_net.lua — клиентские уведомления (чат)
-- --------------------------------------------------------------------

CreateClientConVar("adminneo_chat_notify", "1", true, false, "Уведомления AdminNeo в чате")

AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

local function printLine(color, text)
	chat.AddText(C.PrefixColor, C.Prefix .. " ", color, text)
end

local function printMultiline(color, text)
	for line in string.gmatch(text, "[^\r\n]+") do
		printLine(color, line)
	end
end

net.Receive("AdminNeo_Notify", function()
	local multiline = net.ReadBit() == 1
	local text = net.ReadString()
	local color = net.ReadColor()

	if not GetConVar("adminneo_chat_notify"):GetBool() then return end

	if multiline then
		printMultiline(color, text)
	else
		printLine(color, text)
	end
end)

-- --------------------------------------------------------------------
--  cl_effects.lua — слепота и прочие эффекты
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local BlindUntil = 0

net.Receive("AdminNeo_Blind", function()
	local duration = net.ReadFloat()

	if duration <= 0 then
		BlindUntil = 0
	else
		BlindUntil = RealTime() + duration
	end
end)

hook.Add("HUDPaint", "AdminNeo_Blind", function()
	local left = BlindUntil - RealTime()
	if left <= 0 then return end

	surface.SetDrawColor(0, 0, 0, 255)
	surface.DrawRect(0, 0, ScrW(), ScrH())

	draw.SimpleText(string.format("Зрение вернётся через %d", math.ceil(left)),
		"DermaDefaultBold", ScrW() / 2, ScrH() * 0.4, Color(255, 90, 90), 1, 1)
end)

net.Receive("AdminNeo_Motd", function()
	local kind = net.ReadUInt(2)
	local payload = net.ReadString()

	if kind == 0 and not string.match(payload or "", "^https?://") then return end
	if kind == 1 and (payload or "") == "" then return end

	if IsValid(AdminNeo.MotdFrame) then
		AdminNeo.MotdFrame:Remove()
	end

	local ACCENT = Color(84, 182, 255)

	local frame = vgui.Create("DFrame")
	frame:SetSize(math.min(ScrW() - 160, 980), math.min(ScrH() - 140, 720))
	frame:Center()
	frame:SetTitle("")
	frame:ShowCloseButton(false)
	frame:MakePopup()

	local hostname = "Garry's Mod"

	if isfunction(GetHostName) then
		local ok, value = pcall(GetHostName)
		if ok and value and value ~= "" then
			hostname = string.upper(value)
		end
	end

	frame.Paint = function(self, w, h)
		draw.RoundedBox(10, 0, 0, w, h, Color(16, 18, 24))
		draw.RoundedBox(0, 0, 0, w, 56, Color(24, 27, 34))

		surface.SetDrawColor(ACCENT)
		surface.DrawRect(0, 55, w, 1)

		draw.SimpleText("MOTD", "DermaLarge", 18, 15, ACCENT)
		draw.SimpleText(hostname, "DermaDefault", 96, 24, Color(146, 155, 170))

		draw.RoundedBox(0, 0, h - 48, w, 48, Color(20, 23, 29))
		draw.SimpleText("Открыть снова: !motd", "DermaDefault", 18, h - 30, Color(146, 155, 170))
	end

	local closeX = vgui.Create("DButton", frame)
	closeX:SetPos(frame:GetWide() - 42, 14)
	closeX:SetSize(28, 28)
	closeX:SetText("×")
	closeX:SetFont("DermaLarge")
	closeX:SetTextColor(Color(200, 205, 215))
	closeX.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, self:IsHovered() and Color(64, 42, 46) or Color(38, 32, 36))
	end
	closeX.DoClick = function()
		frame:Remove()
	end

	local html = vgui.Create("HTML", frame)
	html:SetPos(10, 64)
	html:SetSize(frame:GetWide() - 20, frame:GetTall() - 64 - 56)

	local function load()
		if kind == 0 then
			html:OpenURL(payload)
		else
			pcall(function() html:SetAllowNonAsciiCharacters(true) end)
			html:SetHTML(payload)
		end
	end

	load()

	local reload = vgui.Create("DButton", frame)
	reload:SetPos(frame:GetWide() - 226, frame:GetTall() - 38)
	reload:SetSize(110, 28)
	reload:SetText("Обновить")
	reload:SetTextColor(Color(220, 228, 240))
	reload.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, self:IsHovered() and Color(42, 48, 60) or Color(31, 35, 43))
	end
	reload.DoClick = load

	local close = vgui.Create("DButton", frame)
	close:SetPos(frame:GetWide() - 110, frame:GetTall() - 38)
	close:SetSize(100, 28)
	close:SetText("Закрыть")
	close:SetTextColor(Color(220, 228, 240))
	close.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, self:IsHovered() and Color(42, 48, 60) or Color(31, 35, 43))
	end
	close.DoClick = function()
		frame:Remove()
	end

	if AdminNeo.Theme then
		AdminNeo.Theme.Apply(frame)
	end

	AdminNeo.MotdFrame = frame
end)


net.Receive("AdminNeo_Sound", function()
	local path = net.ReadString()
	if path == "" then return end

	pcall(function() surface.PlaySound(path) end)
end)

-- --------------------------------------------------------------------
--  cl_teams.lua — приём списка команд
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

net.Receive("AdminNeo_Teams", function()
	local count = net.ReadUInt(8)

	for _ = 1, count do
		local index = net.ReadUInt(16)
		local name = net.ReadString()
		local r = net.ReadUInt(8)
		local g = net.ReadUInt(8)
		local b = net.ReadUInt(8)

		if index > 0 and name ~= "" then
			team.SetUp(index, name, Color(r, g, b), false)
		end
	end
end)
