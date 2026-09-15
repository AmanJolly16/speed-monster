--!strict
--[[
    PremiumBenefitsViewBinder.luau
    Binds the PremiumBenefitsPanel ScreenGui:
    - LeftBar 'PremiumButton' opens/closes the Premium benefits modal via ModalUtil.
    - Matches exact Studio hierarchy:
      ScreenGui: PremiumBenefitsPanel
      └── Frame: Frame
          ├── Exit (GuiButton)
          ├── Background1 (ImageLabel)
          └── MainPremiumBox (GuiObject)
              ├── UpgradeButton (GuiButton) -> Prompts MarketplaceService:PromptPremiumPurchase(player)
              ├── BottomStatement (GuiObject) -> TextLabel: "Unlock all these benefits and more when you upgrade!" / "All Premium benefits added!"
              ├── CheckMark (ImageLabel x3) -> Visible when player has Roblox Premium, hidden otherwise
              ├── ChestImage, SpeedImage, WheelImage
              └── Chest, Speed, Wheel (TextLabels)
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local ModalUtil = require(script.Parent.ModalUtil)

local localPlayer = Players.LocalPlayer

local STATEMENT_NO_PREMIUM = "Unlock all these benefits and more when you upgrade!"
local STATEMENT_PREMIUM = "All Premium benefits added!"

local PremiumBenefitsViewBinder = {}
PremiumBenefitsViewBinder.__index = PremiumBenefitsViewBinder

function PremiumBenefitsViewBinder.new(dataController: any?, monetizationController: any?)
	local self = setmetatable({}, PremiumBenefitsViewBinder)
	self._dataController = dataController
	self._monetizationController = monetizationController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- HUD Open Button
	self._openButton = nil :: GuiButton?
	self._openConn = nil :: RBXScriptConnection?

	-- UI References
	self._screenGui = nil :: ScreenGui?
	self._modalFrame = nil :: Frame?
	self._exitButton = nil :: GuiButton?
	self._exitConn = nil :: RBXScriptConnection?

	self._mainPremiumBox = nil :: GuiObject?
	self._upgradeButton = nil :: GuiButton?
	self._upgradeConn = nil :: RBXScriptConnection?
	self._bottomStatementLabel = nil :: TextLabel?
	self._checkMarks = {} :: { GuiObject }

	return self
end

function PremiumBenefitsViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self:_enforceNoResetOnSpawn()
	self:_bindUI()
	self:_updateUI()

	-- Re-bind if PlayerGui descendants change or character respawns
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("GuiButton") and (descendant.Name == "PremiumButton" or descendant.Name == "Exit" or descendant.Name == "UpgradeButton") then
				task.defer(function()
					self:_bindUI()
					self:_updateUI()
				end)
			elseif descendant:IsA("ScreenGui") and descendant.Name == "PremiumBenefitsPanel" then
				descendant.ResetOnSpawn = false
				task.defer(function()
					self:_bindUI()
					self:_updateUI()
				end)
			end
		end)
	)

	-- Real-time Premium status updates
	table.insert(
		self._connections,
		localPlayer:GetPropertyChangedSignal("MembershipType"):Connect(function()
			self:_updateUI()
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerMembershipChanged:Connect(function(changedPlayer: Player)
			if changedPlayer == localPlayer then
				self:_updateUI()
			end
		end)
	)

	table.insert(
		self._connections,
		MarketplaceService.PromptPremiumPurchaseFinished:Connect(function()
			task.delay(0.5, function()
				self:_updateUI()
			end)
		end)
	)
end

function PremiumBenefitsViewBinder:Start(): ()
	self:_bindUI()
	self:_updateUI()
end

function PremiumBenefitsViewBinder:_enforceNoResetOnSpawn(): ()
	if not self._playerGui then
		return
	end
	local screenGui = self._playerGui:FindFirstChild("PremiumBenefitsPanel") :: ScreenGui?
	if screenGui then
		screenGui.ResetOnSpawn = false
	end
end

function PremiumBenefitsViewBinder:_bindUI(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	-- 1. Find Open Button in LeftPanel -> LeftBar (Exact name: PremiumButton)
	local openBtn = playerGui:FindFirstChild("PremiumButton", true) :: GuiButton?
	if not openBtn then
		local leftPanel = playerGui:FindFirstChild("LeftPanel", true) or playerGui:FindFirstChild("LeftBar", true)
		if leftPanel then
			openBtn = leftPanel:FindFirstChild("PremiumButton", true) :: GuiButton?
		end
	end

	if openBtn and openBtn:IsA("GuiButton") and self._openButton ~= openBtn then
		self._openButton = openBtn
		if self._openConn then
			self._openConn:Disconnect()
			self._openConn = nil
		end
		self._openConn = openBtn.Activated:Connect(function()
			SoundUtil.playSound("ClickOnUi")
			if self._modalFrame then
				ModalUtil.toggle(self._modalFrame)
				self:_updateUI()
			end
		end)
	end

	-- 2. Find PremiumBenefitsPanel & Modal Frame
	local screenGui = playerGui:FindFirstChild("PremiumBenefitsPanel") :: ScreenGui?
	if not screenGui then
		for _, gui in playerGui:GetChildren() do
			if gui:IsA("ScreenGui") and (gui.Name == "PremiumBenefitsPanel" or string.find(string.lower(gui.Name), "premium")) then
				screenGui = gui
				break
			end
		end
	end

	if not screenGui then
		return
	end

	self._screenGui = screenGui
	screenGui.ResetOnSpawn = false

	local mainFrame = screenGui:FindFirstChild("Frame", true) :: Frame?
		or screenGui:FindFirstChildWhichIsA("Frame", true)
	if not mainFrame then
		return
	end

	self._modalFrame = mainFrame

	-- 3. Exit Button
	local exitBtn = mainFrame:FindFirstChild("Exit", true) :: GuiButton?
	if not exitBtn then
		for _, desc in mainFrame:GetDescendants() do
			if desc:IsA("GuiButton") and (string.lower(desc.Name) == "exit" or string.lower(desc.Name) == "close" or string.lower(desc.Name) == "x") then
				exitBtn = desc
				break
			end
		end
	end

	if exitBtn and exitBtn:IsA("GuiButton") and self._exitButton ~= exitBtn then
		self._exitButton = exitBtn
		if self._exitConn then
			self._exitConn:Disconnect()
			self._exitConn = nil
		end
		self._exitConn = exitBtn.Activated:Connect(function()
			SoundUtil.playSound("ClickOnUi")
			if self._modalFrame then
				ModalUtil.close(self._modalFrame)
			end
		end)
	end

	-- 4. MainPremiumBox & Inner Elements
	local premiumBox = mainFrame:FindFirstChild("MainPremiumBox", true) :: GuiObject? or mainFrame
	self._mainPremiumBox = premiumBox

	-- UpgradeButton
	local upgradeBtn = premiumBox:FindFirstChild("UpgradeButton", true) :: GuiButton?
	if not upgradeBtn then
		for _, desc in premiumBox:GetDescendants() do
			if desc:IsA("GuiButton") and desc ~= self._exitButton and string.find(string.lower(desc.Name), "upgrade") then
				upgradeBtn = desc
				break
			end
		end
	end

	if upgradeBtn and upgradeBtn:IsA("GuiButton") and self._upgradeButton ~= upgradeBtn then
		self._upgradeButton = upgradeBtn
		if self._upgradeConn then
			self._upgradeConn:Disconnect()
			self._upgradeConn = nil
		end
		self._upgradeConn = upgradeBtn.Activated:Connect(function()
			SoundUtil.playSound("ClickOnUi")
			print("[PremiumBenefitsViewBinder] Prompting Roblox Premium Purchase...")
			pcall(function()
				MarketplaceService:PromptPremiumPurchase(localPlayer)
			end)
		end)
	end

	-- BottomStatement TextLabel
	local bottomStatement = premiumBox:FindFirstChild("BottomStatement", true) :: GuiObject?
	local statementLabel: TextLabel? = nil
	if bottomStatement then
		statementLabel = bottomStatement:FindFirstChildOfClass("TextLabel")
			or (bottomStatement:IsA("TextLabel") and bottomStatement or nil)
	end
	if not statementLabel then
		for _, desc in premiumBox:GetDescendants() do
			if desc:IsA("TextLabel") and desc ~= upgradeBtn and desc.Name ~= "Chest" and desc.Name ~= "Speed" and desc.Name ~= "Wheel" then
				statementLabel = desc
				break
			end
		end
	end
	self._bottomStatementLabel = statementLabel

	-- CheckMarks (ImageLabels named "CheckMark")
	table.clear(self._checkMarks)
	for _, desc in premiumBox:GetDescendants() do
		if desc:IsA("GuiObject") and desc.Name == "CheckMark" then
			table.insert(self._checkMarks, desc)
		end
	end
end

--[[
    Updates checkmarks, upgrade button visibility, and bottom statement text
    based on whether the player has an active Roblox Premium membership.
]]
function PremiumBenefitsViewBinder:_updateUI(): ()
	local hasPremium = localPlayer.MembershipType == Enum.MembershipType.Premium

	-- 1. CheckMarks: Visible if premium, hidden otherwise
	for _, checkMark in ipairs(self._checkMarks) do
		checkMark.Visible = hasPremium
	end

	-- 2. UpgradeButton: Hidden if premium, visible otherwise
	if self._upgradeButton then
		self._upgradeButton.Visible = not hasPremium
	end

	-- 3. BottomStatement: Update text
	if self._bottomStatementLabel then
		if hasPremium then
			self._bottomStatementLabel.Text = STATEMENT_PREMIUM
		else
			self._bottomStatementLabel.Text = STATEMENT_NO_PREMIUM
		end
	end
end

function PremiumBenefitsViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)

	if self._openConn then
		self._openConn:Disconnect()
		self._openConn = nil
	end
	if self._exitConn then
		self._exitConn:Disconnect()
		self._exitConn = nil
	end
	if self._upgradeConn then
		self._upgradeConn:Disconnect()
		self._upgradeConn = nil
	end
	table.clear(self._checkMarks)
end

return PremiumBenefitsViewBinder
