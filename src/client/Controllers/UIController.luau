--!strict
--[[
    UIController.luau
    Centralized UI coordinator for SpeedMonster.
    Manages HUD views, modal binders (Rebirth, Trails, Auras, Quests, Fortune Wheel, Rewards,
    Teleport Confirmations, Robux Shop), Race UI binders, and global UI sound effects.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

local PlayerScripts = localPlayer:WaitForChild("PlayerScripts")
local ClientFolder = PlayerScripts:WaitForChild("Client")
local UIFolder = ClientFolder:WaitForChild("UI")

local HUDViewBinderModule = require(UIFolder:WaitForChild("HUDViewBinder") :: ModuleScript)
local RebirthViewBinderModule = require(UIFolder:WaitForChild("RebirthViewBinder") :: ModuleScript)
local TrailsViewBinderModule = require(UIFolder:WaitForChild("TrailsViewBinder") :: ModuleScript)
local AurasViewBinderModule = require(UIFolder:WaitForChild("AurasViewBinder") :: ModuleScript)
local QuestsViewBinderModule = require(UIFolder:WaitForChild("QuestsViewBinder") :: ModuleScript)
local StepFeedbackViewBinderModule = require(UIFolder:WaitForChild("StepFeedbackViewBinder") :: ModuleScript)
local RaceUIViewBinderModule = require(UIFolder:WaitForChild("RaceUIViewBinder") :: ModuleScript)
local RacePodiumViewBinderModule = require(UIFolder:WaitForChild("RacePodiumViewBinder") :: ModuleScript)
local WheelViewBinderModule = require(UIFolder:WaitForChild("WheelViewBinder") :: ModuleScript)
local RewardsViewBinderModule = require(UIFolder:WaitForChild("RewardsViewBinder") :: ModuleScript)
local MilestonePopupViewBinderModule = require(UIFolder:WaitForChild("MilestonePopupViewBinder") :: ModuleScript)
local ShopViewBinderModule = require(UIFolder:WaitForChild("ShopViewBinder") :: ModuleScript)
local LeaderboardViewBinderModule = require(UIFolder:WaitForChild("LeaderboardViewBinder") :: ModuleScript)
local TeleportConfirmViewBinderModule = require(UIFolder:WaitForChild("TeleportConfirmViewBinder") :: ModuleScript)
local ChestRewardViewBinderModule = require(UIFolder:WaitForChild("ChestRewardViewBinder") :: ModuleScript)
local SettingsViewBinderModule = require(UIFolder:WaitForChild("SettingsViewBinder") :: ModuleScript)
local PurchaseConfirmationViewBinderModule = require(UIFolder:WaitForChild("PurchaseConfirmationViewBinder") :: ModuleScript)
local PremiumBenefitsViewBinderModule = require(UIFolder:WaitForChild("PremiumBenefitsViewBinder") :: ModuleScript)
local HelpViewBinderModule = require(UIFolder:WaitForChild("HelpViewBinder") :: ModuleScript)

local UIController = {}
UIController.__index = UIController

function UIController.new(
	dataController: any,
	rebirthController: any,
	equipmentController: any,
	raceController: any,
	questController: any,
	wheelController: any?,
	rewardController: any?,
	monetizationController: any?,
	leaderboardController: any?,
	zoneController: any?,
	worldController: any?,
	settingsController: any?
)
	local self = setmetatable({}, UIController)
	self._dataController = dataController
	self._rebirthController = rebirthController
	self._equipmentController = equipmentController
	self._raceController = raceController
	self._questController = questController
	self._wheelController = wheelController
	self._rewardController = rewardController
	self._monetizationController = monetizationController
	self._leaderboardController = leaderboardController
	self._zoneController = zoneController
	self._worldController = worldController
	self._settingsController = settingsController

	self._hudBinder = HUDViewBinderModule.new(dataController)
	self._rebirthBinder = RebirthViewBinderModule.new(dataController, rebirthController)
	self._trailsBinder = TrailsViewBinderModule.new(dataController, equipmentController, monetizationController)
	self._aurasBinder = AurasViewBinderModule.new(dataController, equipmentController, monetizationController)
	self._questsBinder = QuestsViewBinderModule.new(dataController, questController)
	self._stepFeedbackBinder = StepFeedbackViewBinderModule.new(dataController)
	self._raceUiBinder = RaceUIViewBinderModule.new(raceController)
	self._racePodiumBinder = RacePodiumViewBinderModule.new(raceController)
	self._wheelBinder = WheelViewBinderModule.new(dataController, wheelController, monetizationController)
	self._rewardsBinder = RewardsViewBinderModule.new(dataController, rewardController)
	self._milestonePopupBinder = MilestonePopupViewBinderModule.new(dataController, rebirthController, equipmentController)
	self._shopBinder = ShopViewBinderModule.new(dataController, monetizationController)
	self._leaderboardBinder = LeaderboardViewBinderModule.new(leaderboardController)
	self._teleportConfirmBinder = TeleportConfirmViewBinderModule.new(zoneController)
	self._chestRewardBinder = ChestRewardViewBinderModule.new(dataController)
	self._settingsBinder = SettingsViewBinderModule.new(dataController, settingsController)
	self._purchaseConfirmationBinder = PurchaseConfirmationViewBinderModule.new(dataController, monetizationController)
	self._premiumBenefitsBinder = PremiumBenefitsViewBinderModule.new(dataController, monetizationController)
	self._helpBinder = HelpViewBinderModule.new()

	-- Inject Navigation Binders into AurasViewBinder and TrailsViewBinder
	if self._aurasBinder and typeof(self._aurasBinder.SetNavigationBinders) == "function" then
		self._aurasBinder:SetNavigationBinders(self._wheelBinder, self._rewardsBinder)
	end
	if self._trailsBinder and typeof(self._trailsBinder.SetNavigationBinders) == "function" then
		self._trailsBinder:SetNavigationBinders(self._wheelBinder, self._rewardsBinder)
	end

	-- Inject PurchaseConfirmationBinder into MonetizationController
	if monetizationController and typeof(monetizationController.SetPurchaseConfirmationBinder) == "function" then
		monetizationController:SetPurchaseConfirmationBinder(self._purchaseConfirmationBinder)
	end

	-- Inject ViewBinders into WorldController if available
	if worldController then
		if typeof(worldController.SetTeleportConfirmBinder) == "function" then
			worldController:SetTeleportConfirmBinder(self._teleportConfirmBinder)
		end
		if typeof(worldController.SetChestRewardBinder) == "function" then
			worldController:SetChestRewardBinder(self._chestRewardBinder)
		end
	end

	self._connections = {} :: { RBXScriptConnection }

	return self
end

function UIController:Init(): ()
	self:_enforceNoResetOnSpawn()

	self._hudBinder:Init()
	self._rebirthBinder:Init()
	self._trailsBinder:Init()
	self._aurasBinder:Init()
	self._questsBinder:Init()
	self._stepFeedbackBinder:Init()
	self._raceUiBinder:Init()
	self._racePodiumBinder:Init()
	self._wheelBinder:Init()
	self._rewardsBinder:Init()
	self._milestonePopupBinder:Init()
	self._shopBinder:Init()
	self._leaderboardBinder:Init()
	self._teleportConfirmBinder:Init()
	self._chestRewardBinder:Init()
	self._settingsBinder:Init()
	self._purchaseConfirmationBinder:Init()
	self._premiumBenefitsBinder:Init()
	self._helpBinder:Init()

	-- Global button click sound handler (plays ClickOnUi for any GuiButton in PlayerGui)
	self:_setupGlobalButtonClickSounds()

	-- Enforce Landscape orientation for mobile devices
	pcall(function()
		StarterGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	end)

	local playerGui = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 5) :: PlayerGui?
	if playerGui then
		pcall(function()
			playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
		end)
		table.insert(
			self._connections,
			playerGui.ChildAdded:Connect(function(child)
				if child:IsA("ScreenGui") and child.Name ~= "Chat" and child.Name ~= "Freecam" then
					child.ResetOnSpawn = false
				end
			end)
		)
	end

	-- Global respawn coordinator: guarantees UI never reverts or breaks on character death/respawn
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function()
			task.defer(function()
				self:_onCharacterRespawned()
			end)
			task.delay(0.2, function()
				self:_onCharacterRespawned()
			end)
			task.delay(0.6, function()
				self:_onCharacterRespawned()
			end)
		end)
	)
end

function UIController:Start(): ()
	self:_enforceNoResetOnSpawn()
	self._hudBinder:Start()
	self._rebirthBinder:Start()
	self._trailsBinder:Start()
	self._aurasBinder:Start()
	self._questsBinder:Start()
	self._stepFeedbackBinder:Start()
	self._raceUiBinder:Start()
	self._racePodiumBinder:Start()
	self._wheelBinder:Start()
	self._rewardsBinder:Start()
	self._milestonePopupBinder:Start()
	self._shopBinder:Start()
	self._leaderboardBinder:Start()
	self._teleportConfirmBinder:Start()
	self._chestRewardBinder:Start()
	self._settingsBinder:Start()
	self._premiumBenefitsBinder:Start()
	self._helpBinder:Start()
	print("[UIController] Initialized HUD, Rebirth, Trails, Auras, Quests, Fortune Wheel, Rewards, Robux Shop, Teleport Confirm, Chest Rewards, Step Feedback, Milestone Popups, Settings, Race, Leaderboard, Premium Benefits, and Help view binders.")
end

--[[
    Enforces ResetOnSpawn = false on all game ScreenGuis so Roblox does NOT destroy/re-clone them on character respawn.
]]
function UIController:_enforceNoResetOnSpawn(): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") and child.Name ~= "Chat" and child.Name ~= "Freecam" then
			child.ResetOnSpawn = false
		end
	end
end

--[[
    Triggered on character respawn to guarantee all UI binders re-bind to valid instances and refresh to live data.
]]
function UIController:_onCharacterRespawned(): ()
	self:_enforceNoResetOnSpawn()

	if self._hudBinder then
		if typeof(self._hudBinder._attemptBind) == "function" then
			self._hudBinder:_attemptBind()
		end
		if typeof(self._hudBinder._updateHUD) == "function" then
			self._hudBinder:_updateHUD()
		end
	end
	if self._rebirthBinder and typeof(self._rebirthBinder._updateView) == "function" then
		self._rebirthBinder:_updateView()
	end
	if self._questsBinder and typeof(self._questsBinder._updateView) == "function" then
		self._questsBinder:_updateView()
	end
	if self._trailsBinder and typeof(self._trailsBinder._updateAllCards) == "function" then
		self._trailsBinder:_updateAllCards()
	end
	if self._aurasBinder and typeof(self._aurasBinder._updateAllCards) == "function" then
		self._aurasBinder:_updateAllCards()
	end
	if self._rewardsBinder and typeof(self._rewardsBinder._updateUI) == "function" then
		self._rewardsBinder:_bindStudioRewards()
		self._rewardsBinder:_bindHUDButton()
		self._rewardsBinder:_updateUI()
	end
	if self._wheelBinder and typeof(self._wheelBinder._updateView) == "function" then
		self._wheelBinder:_updateView()
	end
	if self._milestonePopupBinder and typeof(self._milestonePopupBinder._updateView) == "function" then
		self._milestonePopupBinder:_updateView()
	end
	if self._shopBinder then
		if typeof(self._shopBinder._attemptBind) == "function" then
			self._shopBinder:_attemptBind()
		end
		if typeof(self._shopBinder._updateUI) == "function" then
			self._shopBinder:_updateUI()
		end
	end
	if self._teleportConfirmBinder then
		if typeof(self._teleportConfirmBinder._attemptBind) == "function" then
			self._teleportConfirmBinder:_attemptBind()
		end
	end
	if self._chestRewardBinder then
		if typeof(self._chestRewardBinder._attemptBindPopup) == "function" then
			self._chestRewardBinder:_attemptBindPopup()
		end
	end
	if self._settingsBinder then
		if typeof(self._settingsBinder._bindUI) == "function" then
			self._settingsBinder:_bindUI()
		end
		if typeof(self._settingsBinder._updateControls) == "function" then
			self._settingsBinder:_updateControls()
		end
	end
	if self._premiumBenefitsBinder then
		if typeof(self._premiumBenefitsBinder._bindUI) == "function" then
			self._premiumBenefitsBinder:_bindUI()
		end
		if typeof(self._premiumBenefitsBinder._updateUI) == "function" then
			self._premiumBenefitsBinder:_updateUI()
		end
	end
	if self._helpBinder then
		if typeof(self._helpBinder._bindUI) == "function" then
			self._helpBinder:_bindUI()
		end
		if typeof(self._helpBinder._renderPage) == "function" then
			self._helpBinder:_renderPage()
		end
	end

	self:_setupGlobalButtonClickSounds()
end

function UIController:_setupGlobalButtonClickSounds(): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 10) :: PlayerGui?
	if not playerGui then
		return
	end

	local function hookButton(instance: Instance)
		if instance:IsA("GuiButton") then
			if instance:GetAttribute("ClickSoundHooked") then
				return
			end
			instance:SetAttribute("ClickSoundHooked", true)

			table.insert(
				self._connections,
				instance.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
				end)
			)
		end
	end

	for _, descendant in playerGui:GetDescendants() do
		hookButton(descendant)
	end

	table.insert(
		self._connections,
		playerGui.DescendantAdded:Connect(function(descendant)
			hookButton(descendant)
		end)
	)
end

function UIController:GetTeleportConfirmBinder(): any
	return self._teleportConfirmBinder
end

function UIController:GetChestRewardBinder(): any
	return self._chestRewardBinder
end

function UIController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)

	self._hudBinder:Destroy()
	self._rebirthBinder:Destroy()
	self._trailsBinder:Destroy()
	self._aurasBinder:Destroy()
	self._questsBinder:Destroy()
	self._stepFeedbackBinder:Destroy()
	self._raceUiBinder:Destroy()
	self._racePodiumBinder:Destroy()
	self._wheelBinder:Destroy()
	self._rewardsBinder:Destroy()
	self._milestonePopupBinder:Destroy()
	self._shopBinder:Destroy()
	self._leaderboardBinder:Destroy()
	self._teleportConfirmBinder:Destroy()
	self._chestRewardBinder:Destroy()
	self._settingsBinder:Destroy()
	self._premiumBenefitsBinder:Destroy()
	self._helpBinder:Destroy()
end

return UIController
