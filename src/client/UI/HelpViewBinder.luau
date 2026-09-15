--!strict
--[[
    HelpViewBinder.luau
    Binds the HelpPanel ScreenGui and LeftPanel HelpButton:
    - LeftBar 'HelpButton' opens/closes the Help / How-To-Play modal via ModalUtil.
    - Matches exact Studio hierarchy:
      ScreenGui: HelpPanel
      └── Frame: Frame
          ├── Exit (GuiButton)
          ├── Background1 (ImageLabel)
          │   └── HeadingHelp (GuiObject)
          │       ├── Step1 (TextLabel)
          │       ├── Step2 (TextLabel)
          │       ├── Step3 (TextLabel)
          │       └── Step4 (TextLabel)
          └── MainHelpBox (GuiObject)
              ├── NextButton (GuiButton) -> Advances to next step (Page 1/4 -> 2/4 -> 3/4 -> 4/4)
              ├── PreviousButton (GuiButton) -> Goes back to previous step
              ├── PageNumber (TextLabel) -> Shows "Page 1/4" .. "Page 4/4"
              ├── Step1Image, Step2Image, Step3Image, Step4Image (ImageLabels)
              └── BottomStatement (GuiObject)
                  ├── Step1 (TextLabel)
                  ├── Step2 (TextLabel)
                  ├── Step3 (TextLabel)
                  └── Step4 (TextLabel)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local ModalUtil = require(script.Parent.ModalUtil)

local localPlayer = Players.LocalPlayer

local TOTAL_PAGES = 4

local HelpViewBinder = {}
HelpViewBinder.__index = HelpViewBinder

function HelpViewBinder.new()
	local self = setmetatable({}, HelpViewBinder)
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

	-- Navigation Controls
	self._nextButton = nil :: GuiButton?
	self._nextConn = nil :: RBXScriptConnection?
	self._prevButton = nil :: GuiButton?
	self._prevConn = nil :: RBXScriptConnection?
	self._pageNumberLabel = nil :: TextLabel?

	-- Step Elements (Only visibility is toggled; text is never overwritten)
	self._stepHeadingTexts = {} :: { [number]: TextLabel }
	self._stepBottomTexts = {} :: { [number]: TextLabel }
	self._stepImages = {} :: { [number]: GuiObject }

	self._currentPage = 1

	return self
end

function HelpViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self:_enforceNoResetOnSpawn()
	self:_bindUI()
	self:_renderPage()

	-- Re-bind if PlayerGui descendants change or character respawns
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("GuiButton") and (descendant.Name == "HelpButton" or descendant.Name == "Exit" or descendant.Name == "NextButton" or descendant.Name == "PreviousButton") then
				task.defer(function()
					self:_bindUI()
					self:_renderPage()
				end)
			elseif descendant:IsA("ScreenGui") and descendant.Name == "HelpPanel" then
				descendant.ResetOnSpawn = false
				task.defer(function()
					self:_bindUI()
					self:_renderPage()
				end)
			end
		end)
	)
end

function HelpViewBinder:Start(): ()
	self:_bindUI()
	self:_renderPage()

	-- Ensure starts closed
	if self._modalFrame then
		self._modalFrame.Visible = false
	end
end

function HelpViewBinder:_enforceNoResetOnSpawn(): ()
	if not self._playerGui then
		return
	end
	local screenGui = self._playerGui:FindFirstChild("HelpPanel") :: ScreenGui?
	if screenGui then
		screenGui.ResetOnSpawn = false
	end
end

function HelpViewBinder:_bindUI(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	-- 1. Find Open Button in LeftPanel -> LeftBar (Exact name: HelpButton)
	local openBtn = playerGui:FindFirstChild("HelpButton", true) :: GuiButton?
	if not openBtn then
		local leftPanel = playerGui:FindFirstChild("LeftPanel", true) or playerGui:FindFirstChild("LeftBar", true)
		if leftPanel then
			openBtn = leftPanel:FindFirstChild("HelpButton", true) :: GuiButton?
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
			end
		end)
	end

	-- 2. Find HelpPanel & Frame
	local screenGui = playerGui:FindFirstChild("HelpPanel") :: ScreenGui?
		or playerGui:FindFirstChild("HelpPanel", true) :: ScreenGui?

	if screenGui then
		self._screenGui = screenGui
		screenGui.ResetOnSpawn = false

		local frame = screenGui:FindFirstChild("Frame") :: Frame?
			or screenGui:FindFirstChild("Frame", true) :: Frame?

		if frame and frame:IsA("Frame") then
			self._modalFrame = frame

			-- Exit button
			local exit = frame:FindFirstChild("Exit", true) :: GuiButton?
			if exit and exit:IsA("GuiButton") and self._exitButton ~= exit then
				self._exitButton = exit
				if self._exitConn then
					self._exitConn:Disconnect()
					self._exitConn = nil
				end
				self._exitConn = exit.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					if self._modalFrame then
						ModalUtil.close(self._modalFrame)
					end
				end)
			end

			-- A. Background1 -> HeadingHelp (Step1, Step2, Step3, Step4)
			table.clear(self._stepHeadingTexts)
			local headingHelp = frame:FindFirstChild("HeadingHelp", true)
			if headingHelp then
				for i = 1, TOTAL_PAGES do
					local lbl = headingHelp:FindFirstChild(`Step{i}`, true) :: TextLabel?
					if lbl and lbl:IsA("TextLabel") then
						self._stepHeadingTexts[i] = lbl
					end
				end
			end

			-- B. MainHelpBox
			local mainHelpBox = frame:FindFirstChild("MainHelpBox", true) or frame

			-- NextButton
			local nextBtn = mainHelpBox:FindFirstChild("NextButton", true) :: GuiButton?
			if nextBtn and nextBtn:IsA("GuiButton") and self._nextButton ~= nextBtn then
				self._nextButton = nextBtn
				if self._nextConn then
					self._nextConn:Disconnect()
					self._nextConn = nil
				end
				self._nextConn = nextBtn.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					self:_nextPage()
				end)
			end

			-- PreviousButton
			local prevBtn = mainHelpBox:FindFirstChild("PreviousButton", true) :: GuiButton?
			if prevBtn and prevBtn:IsA("GuiButton") and self._prevButton ~= prevBtn then
				self._prevButton = prevBtn
				if self._prevConn then
					self._prevConn:Disconnect()
					self._prevConn = nil
				end
				self._prevConn = prevBtn.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					self:_prevPage()
				end)
			end

			-- PageNumber TextLabel
			local pageNum = mainHelpBox:FindFirstChild("PageNumber", true) :: TextLabel?
			if pageNum and pageNum:IsA("TextLabel") then
				self._pageNumberLabel = pageNum
			end

			-- Step Images (Step1Image, Step2Image, Step3Image, Step4Image)
			table.clear(self._stepImages)
			for i = 1, TOTAL_PAGES do
				local img = mainHelpBox:FindFirstChild(`Step{i}Image`, true) :: GuiObject?
				if img and img:IsA("GuiObject") then
					self._stepImages[i] = img
				end
			end

			-- C. BottomStatement (Step1, Step2, Step3, Step4)
			table.clear(self._stepBottomTexts)
			local bottomStatement = mainHelpBox:FindFirstChild("BottomStatement", true) or frame:FindFirstChild("BottomStatement", true)
			if bottomStatement then
				for i = 1, TOTAL_PAGES do
					local lbl = bottomStatement:FindFirstChild(`Step{i}`, true) :: TextLabel?
					if lbl and lbl:IsA("TextLabel") then
						self._stepBottomTexts[i] = lbl
					end
				end
			end
		end
	end
end

function HelpViewBinder:_nextPage(): ()
	if self._currentPage < TOTAL_PAGES then
		self._currentPage += 1
	else
		self._currentPage = 1
	end
	self:_renderPage()
end

function HelpViewBinder:_prevPage(): ()
	if self._currentPage > 1 then
		self._currentPage -= 1
	else
		self._currentPage = TOTAL_PAGES
	end
	self:_renderPage()
end

function HelpViewBinder:_renderPage(): ()
	local page = self._currentPage

	-- 1. Update PageNumber TextLabel
	if self._pageNumberLabel then
		self._pageNumberLabel.Text = `Page {page}/{TOTAL_PAGES}`
	end

	-- 2. Update HeadingHelp Step Texts (Visibility only, preserves Studio text)
	for i = 1, TOTAL_PAGES do
		local lbl = self._stepHeadingTexts[i]
		if lbl then
			lbl.Visible = (i == page)
		end
	end

	-- 3. Update BottomStatement Step Texts (Visibility only, preserves Studio text)
	for i = 1, TOTAL_PAGES do
		local lbl = self._stepBottomTexts[i]
		if lbl then
			lbl.Visible = (i == page)
		end
	end

	-- 4. Update Step Images (Visibility only)
	for i = 1, TOTAL_PAGES do
		local img = self._stepImages[i]
		if img then
			img.Visible = (i == page)
		end
	end
end

function HelpViewBinder:Destroy(): ()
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
	if self._nextConn then
		self._nextConn:Disconnect()
		self._nextConn = nil
	end
	if self._prevConn then
		self._prevConn:Disconnect()
		self._prevConn = nil
	end
end

return HelpViewBinder
