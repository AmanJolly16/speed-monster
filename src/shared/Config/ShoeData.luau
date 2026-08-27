--!strict
--[[
    ShoeData.luau
    Catalog of all shoes with speed requirements, multipliers, and visual properties.
]]

export type ShoeDefinition = {
	Id: string,
	DisplayName: string,
	RequiredSpeed: number,
	Multiplier: number,
	Color: Color3,
	Description: string,
}

local ShoeCatalog: { [string]: ShoeDefinition } = {
	["Default"] = {
		Id = "Default",
		DisplayName = "Default Sneakers",
		RequiredSpeed = 0,
		Multiplier = 1.0,
		Color = Color3.fromRGB(200, 200, 200),
		Description = "Standard everyday sneakers.",
	},
	["RunnerSpikes"] = {
		Id = "RunnerSpikes",
		DisplayName = "Runner Spikes",
		RequiredSpeed = 250,
		Multiplier = 1.5,
		Color = Color3.fromRGB(255, 120, 0),
		Description = "Lightweight track spikes providing a +50% speed boost.",
	},
	["NeonDashers"] = {
		Id = "NeonDashers",
		DisplayName = "Neon Dashers",
		RequiredSpeed = 1000,
		Multiplier = 2.2,
		Color = Color3.fromRGB(0, 255, 180),
		Description = "Glowing neon sneakers with a +120% speed gain boost.",
	},
	["CyberJets"] = {
		Id = "CyberJets",
		DisplayName = "Cyber Jets",
		RequiredSpeed = 5000,
		Multiplier = 3.5,
		Color = Color3.fromRGB(0, 180, 255),
		Description = "Futuristic rocket-assisted boots delivering 3.5x speed gain.",
	},
	["LightningStriders"] = {
		Id = "LightningStriders",
		DisplayName = "Lightning Striders",
		RequiredSpeed = 20000,
		Multiplier = 6.0,
		Color = Color3.fromRGB(255, 230, 0),
		Description = "Electrified striders granting 6x speed per step.",
	},
	["QuantumBoosters"] = {
		Id = "QuantumBoosters",
		DisplayName = "Quantum Boosters",
		RequiredSpeed = 100000,
		Multiplier = 12.0,
		Color = Color3.fromRGB(200, 0, 255),
		Description = "Subatomic warp boots granting a massive 12x speed gain.",
	},
}

local ShoeData = {
	Catalog = ShoeCatalog,
	OrderedList = {
		ShoeCatalog["Default"],
		ShoeCatalog["RunnerSpikes"],
		ShoeCatalog["NeonDashers"],
		ShoeCatalog["CyberJets"],
		ShoeCatalog["LightningStriders"],
		ShoeCatalog["QuantumBoosters"],
	},
}

function ShoeData.getShoe(id: string): ShoeDefinition?
	return ShoeCatalog[id]
end

return ShoeData
