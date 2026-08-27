--!strict
--[[
    Remotes.luau
    Centralized remote creator and getter for safe client-server communication.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local remotesFolder = sharedFolder:FindFirstChild("Remotes") :: Folder?

if RunService:IsServer() and not remotesFolder then
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = sharedFolder
	remotesFolder = folder
end

local Remotes = {}

function Remotes.getOrCreate(className: "RemoteEvent" | "RemoteFunction", name: string): Instance
	local folder = (remotesFolder or sharedFolder:WaitForChild("Remotes")) :: Folder
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end

	if RunService:IsServer() then
		local remote = Instance.new(className)
		remote.Name = name
		remote.Parent = folder
		return remote
	end

	return folder:WaitForChild(name)
end

return Remotes
