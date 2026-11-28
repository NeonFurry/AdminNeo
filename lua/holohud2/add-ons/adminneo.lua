---
--- AdminNeo: плашка наказаний для D/GL4
---

if SERVER then return end

local function build()

	local ELEMENT = {
		name		= "AdminNeo: наказания",
		helptext	= "Плашка бана или джейла",
		parameters	= {
			offset_y	= { name = "Сдвиг по Y", type = HOLOHUD2.PARAM_NUMBER, value = 90, min = 0, max = 2000 },
			show_ban	= { name = "Показывать бан", type = HOLOHUD2.PARAM_BOOL, value = true },
			show_jail	= { name = "Показывать джейл", type = HOLOHUD2.PARAM_BOOL, value = true }
		},
		menu = {
			{ category = "Плашка", parameters = {
				{ id = "offset_y" },
				{ id = "show_ban" },
				{ id = "show_jail" }
			} }
		}
	}

	function ELEMENT:Paint(settings, x, y)

		if not AdminNeo or not AdminNeo.DrawPunishmentPlate then return end
		if not settings then return end

		local plate

		if settings.show_ban and AdminNeo.GetBanPlateRows then
			plate = AdminNeo.GetBanPlateRows()
		end

		if not plate and settings.show_jail and AdminNeo.GetJailPlateRows then
			plate = AdminNeo.GetJailPlateRows()
		end

		if not plate then return end

		AdminNeo.DrawPunishmentPlate(plate.title, plate.accent, plate.rows, plate.footer, settings.offset_y)

	end

	function ELEMENT:PreviewPaint(x, y, w, h, settings)

		if not settings then return end

		local pw = math.min(w - 16, 340)
		local ph = 96
		local px = x + (w - pw) / 2
		local py = y + (h - ph) / 2

		draw.RoundedBox(8, px, py, pw, ph, Color(12, 14, 20, 235))
		draw.RoundedBox(8, px, py, pw, 3, Color(255, 112, 122))
		draw.SimpleText("ВЫ ЗАБАНЕНЫ", "DermaDefaultBold", px + 12, py + 10, Color(255, 112, 122))
		draw.SimpleText("Админ: ...", "DermaDefault", px + 12, py + 34, Color(210, 216, 228))
		draw.SimpleText("Осталось: ...", "DermaDefault", px + 12, py + 52, Color(210, 216, 228))
		draw.SimpleText("Оружие недоступно", "DermaDefault", px + pw - 12, py + 74, Color(150, 158, 172), 2, 0)

	end

	return ELEMENT

end

local function register()

	if not HOLOHUD2 or not HOLOHUD2.element or not HOLOHUD2.PARAM_NUMBER then return false end
	if HOLOHUD2.element.Get and HOLOHUD2.element.Get("adminneo_punish") then return true end

	HOLOHUD2.element.Register("adminneo_punish", build())

	return true

end

if register() then return end

hook.Add("Think", "AdminNeo_DGL4Register", function()

	if not register() then return end

	hook.Remove("Think", "AdminNeo_DGL4Register")

end)
