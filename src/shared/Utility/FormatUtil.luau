--!strict
--[[
    FormatUtil.luau
    Formatting utilities for numbers with comprehensive simulator-scale abbreviations
    (K, M, B, T, Qa, Qi, Sx, Sp, Oc, No, Dc, Ud, Dd, Td, Qad, Qid, Sxd, Spd, Ocd, Nod, Vg, etc.),
    comma separators, and timestamps.
]]

type SuffixEntry = {
	Threshold: number,
	Suffix: string,
}

local SUFFIXES: { SuffixEntry } = {
	{ Threshold = 1e108, Suffix = "Qitg" }, -- Quintrigintillion
	{ Threshold = 1e105, Suffix = "Qatg" }, -- Quattuortrigintillion
	{ Threshold = 1e102, Suffix = "Ttg" }, -- Trestrigintillion
	{ Threshold = 1e99, Suffix = "Dtg" }, -- Duotrigintillion
	{ Threshold = 1e96, Suffix = "Utg" }, -- Untrigintillion
	{ Threshold = 1e93, Suffix = "Tg" }, -- Trigintillion
	{ Threshold = 1e90, Suffix = "Novg" }, -- Novemvigintillion
	{ Threshold = 1e87, Suffix = "Ocvg" }, -- Octovigintillion
	{ Threshold = 1e84, Suffix = "Spvg" }, -- Septenvigintillion
	{ Threshold = 1e81, Suffix = "Sxvg" }, -- Sexvigintillion
	{ Threshold = 1e78, Suffix = "Qivg" }, -- Quinvigintillion
	{ Threshold = 1e75, Suffix = "Qavg" }, -- Quattuorvigintillion
	{ Threshold = 1e72, Suffix = "Tvg" }, -- Tresvigintillion
	{ Threshold = 1e69, Suffix = "Dvg" }, -- Duovigintillion
	{ Threshold = 1e66, Suffix = "Uvg" }, -- Unvigintillion
	{ Threshold = 1e63, Suffix = "Vg" }, -- Vigintillion
	{ Threshold = 1e60, Suffix = "Nod" }, -- Novemdecillion
	{ Threshold = 1e57, Suffix = "Ocd" }, -- Octodecillion
	{ Threshold = 1e54, Suffix = "Spd" }, -- Septendecillion
	{ Threshold = 1e51, Suffix = "Sxd" }, -- Sexdecillion
	{ Threshold = 1e48, Suffix = "Qid" }, -- Quindecillion
	{ Threshold = 1e45, Suffix = "Qad" }, -- Quattuordecillion
	{ Threshold = 1e42, Suffix = "Td" }, -- Tredecillion
	{ Threshold = 1e39, Suffix = "Dd" }, -- Duodecillion
	{ Threshold = 1e36, Suffix = "Ud" }, -- Undecillion
	{ Threshold = 1e33, Suffix = "Dc" }, -- Decillion
	{ Threshold = 1e30, Suffix = "No" }, -- Nonillion
	{ Threshold = 1e27, Suffix = "Oc" }, -- Octillion
	{ Threshold = 1e24, Suffix = "Sp" }, -- Septillion
	{ Threshold = 1e21, Suffix = "Sx" }, -- Sextillion
	{ Threshold = 1e18, Suffix = "Qi" }, -- Quintillion
	{ Threshold = 1e15, Suffix = "Qa" }, -- Quadrillion
	{ Threshold = 1e12, Suffix = "T" }, -- Trillion
	{ Threshold = 1e9, Suffix = "B" }, -- Billion
	{ Threshold = 1e6, Suffix = "M" }, -- Million
	{ Threshold = 1e3, Suffix = "K" }, -- Thousand
}

local FormatUtil = {}

--[[
    Shortens large numbers with standard abbreviations (e.g. 1500 -> 1.5K, 32300 -> 32.3K, 1e15 -> 1Qa, 1e18 -> 1Qi).
    Supports numbers up to 1e108+ with high-precision decimal truncation.
]]
function FormatUtil.formatNumber(n: number): string
	if typeof(n) ~= "number" or n ~= n then
		return "0"
	end

	if n < 0 then
		return "-" .. FormatUtil.formatNumber(-n)
	end

	if n < 1000 then
		return tostring(math.floor(n))
	end

	for _, entry in ipairs(SUFFIXES) do
		if n >= entry.Threshold then
			local val = n / entry.Threshold
			local formatted: string

			if val < 10 then
				formatted = string.format("%.2f", val)
				-- Strip trailing zeros after decimal (e.g. "1.00" -> "1", "1.50" -> "1.5")
				formatted = string.gsub(formatted, "%.00$", "")
				formatted = string.gsub(formatted, "(%..-)0+$", "%1")
			elseif val < 100 then
				formatted = string.format("%.1f", val)
				formatted = string.gsub(formatted, "%.0$", "")
			else
				formatted = string.format("%.0f", math.floor(val))
			end

			return formatted .. entry.Suffix
		end
	end

	return tostring(math.floor(n))
end

--[[
    Formats numbers with comma separators (e.g. 1000000 -> 1,000,000).
]]
function FormatUtil.formatComma(n: number): string
	if typeof(n) ~= "number" or n ~= n then
		return "0"
	end

	local formatted = tostring(math.floor(n))
	local k: number
	while true do
		formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
		if k == 0 then
			break
		end
	end
	return formatted
end

--[[
    Formats seconds into MM:SS or HH:MM:SS strings.
]]
function FormatUtil.formatTime(seconds: number): string
	if typeof(seconds) ~= "number" or seconds ~= seconds then
		return "00:00"
	end

	local totalSecs = math.max(0, math.floor(seconds))
	local hours = math.floor(totalSecs / 3600)
	local mins = math.floor((totalSecs % 3600) / 60)
	local secs = totalSecs % 60

	if hours > 0 then
		return string.format("%02d:%02d:%02d", hours, mins, secs)
	else
		return string.format("%02d:%02d", mins, secs)
	end
end

return FormatUtil
