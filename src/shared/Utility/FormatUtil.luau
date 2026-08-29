--!strict
--[[
    FormatUtil.luau
    Formatting utilities for numbers (K, M, B, T suffixes), commas, and timestamps.
]]

local SUFFIXES = {
	{ Threshold = 1e12, Suffix = "T" },
	{ Threshold = 1e9, Suffix = "B" },
	{ Threshold = 1e6, Suffix = "M" },
	{ Threshold = 1e3, Suffix = "K" },
}

local FormatUtil = {}

--[[
    Shortens large numbers with standard abbreviations (e.g. 1500 -> 1.5K, 32300 -> 32.3K).
]]
function FormatUtil.formatNumber(n: number): string
	if n < 0 then
		return "-" .. FormatUtil.formatNumber(-n)
	end

	if n < 1000 then
		return tostring(math.floor(n))
	end

	for _, entry in SUFFIXES do
		if n >= entry.Threshold then
			local formatted = string.format("%.1f", n / entry.Threshold)
			-- Strip unnecessary trailing .0 (e.g. "10.0K" -> "10K")
			if string.sub(formatted, -2) == ".0" then
				formatted = string.sub(formatted, 1, -3)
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
