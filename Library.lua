-- Rayflare by Vhyse | v3.0

local Rayflare = {
    Settings = {
        Enabled = false,
        AimPart = "Head", 
        AimType = "Camera", 
        Smoothness = 5, 
        TargetLock = true, 
        
        Trigger = {
            TriggerKey = Enum.UserInputType.MouseButton2, 
            TriggerMode = "Hold", 
            IsAiming = false 
        },
        
        TriggerBot = {
            Enabled = false,
            Mode = "Camera",
            TriggerKey = Enum.UserInputType.MouseButton2,
            TriggerMode = "Hold",
            IsAiming = false,
            Delay = 0,
            TeamCheck = {
                Enabled = false
            },
            WallCheck = {
                Enabled = false
            }
        },

        FOV = {
            Visible = true,
            Radius = 150,
            Color = Color3.fromRGB(255, 255, 255),
            Chroma = false
        },
        
        TeamCheck = {
            Enabled = true
        },
        
        WallCheck = {
            Enabled = false
        },
        
        Prediction = {
            Enabled = false,
            X = 0.1,
            Y = 0.1,
            Dynamic = false
        },
        
        Flick = {
            Enabled = false
        }
    },
    
    Connections = {},
    CurrentTarget = nil,
    FOVCircle = nil,
    RayParams = RaycastParams.new(),
    
    wasAiming = false,
    savedCameraCFrame = nil
}

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local VirtualInputManager = game:GetService("VirtualInputManager")
local GuiService = game:GetService("GuiService")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera


local function GetDPIScale()
    local ok, screen = pcall(function()
        return GuiService:GetScreenResolution()
    end)
    if ok and screen and screen.X > 0 and screen.Y > 0 then
        local vp = Workspace.CurrentCamera.ViewportSize
        if vp.X > 0 and vp.Y > 0 then
            return screen.X / vp.X, screen.Y / vp.Y
        end
    end
    return 1, 1
end

if Drawing then
    Rayflare.FOVCircle = Drawing.new("Circle")
    Rayflare.FOVCircle.Thickness = 1.5
    Rayflare.FOVCircle.Filled = false
    Rayflare.FOVCircle.Transparency = 0
    Rayflare.FOVCircle.Visible = false
    Rayflare.FOVCircle.Radius = 0
    Rayflare.FOVCircle.Position = Vector2.new(-9999, -9999) 
else
    warn("[ Rayflare ] Executor does not support Drawing API. FOV Circle will not render.")
end

Rayflare.RayParams.FilterType = Enum.RaycastFilterType.Exclude
Rayflare.RayParams.IgnoreWater = true

local sharedIgnoreList = {}

-- Safe hardware click simulation on a separate thread
local function SimulateClick()
    task.spawn(function()
        if mouse1press and mouse1release then
            mouse1press()
            task.wait(0.03)
            mouse1release()
        elseif mouse1click then
            mouse1click()
        else
            pcall(function()
                local center = Camera.ViewportSize / 2
                -- DPI: SendMouseButtonEvent expects physical pixels, so scale up
                local dpiX, dpiY = GetDPIScale()
                VirtualInputManager:SendMouseButtonEvent(center.X * dpiX, center.Y * dpiY, 0, true, game, 0)
                task.wait(0.03)
                VirtualInputManager:SendMouseButtonEvent(center.X * dpiX, center.Y * dpiY, 0, false, game, 0)
            end)
        end
    end)
end

local function CheckVisibility(targetPart, character)
    if not Rayflare.Settings.WallCheck.Enabled then return true end
    if not LocalPlayer.Character then return false end
    
    local origin = Camera.CFrame.Position
    local direction = targetPart.Position - origin
    
    table.clear(sharedIgnoreList)
    sharedIgnoreList[1] = LocalPlayer.Character
    sharedIgnoreList[2] = character
    
    Rayflare.RayParams.FilterDescendantsInstances = sharedIgnoreList
    local result = Workspace:Raycast(origin, direction, Rayflare.RayParams)
    
    local safety = 0
    while result and not result.Instance.CanCollide and safety < 10 do
        safety = safety + 1
        table.insert(sharedIgnoreList, result.Instance)
        Rayflare.RayParams.FilterDescendantsInstances = sharedIgnoreList
        result = Workspace:Raycast(origin, direction, Rayflare.RayParams)
    end
    
    return not result
end

local function IsValidTarget(player, mousePos)
    if not player or player == LocalPlayer or not player.Character then return false end
    
    local targetPart = player.Character:FindFirstChild(Rayflare.Settings.AimPart)
    local humanoid = player.Character:FindFirstChild("Humanoid")
    
    if not targetPart or not humanoid or humanoid.Health <= 0 then return false end
    
    if Rayflare.Settings.TeamCheck.Enabled and LocalPlayer.Team and player.Team == LocalPlayer.Team then 
        return false 
    end
    
    local screenPos, onScreen = Camera:WorldToViewportPoint(targetPart.Position)
    if not onScreen then return false end
    
    -- Both in logical space; FOV.Radius is also treated as logical
    local dist = (Vector2.new(screenPos.X, screenPos.Y) - mousePos).Magnitude
    if dist > Rayflare.Settings.FOV.Radius then return false end
    
    return true, dist, targetPart
end

local function GetClosestTarget(mousePos)
    local closestPlayer = nil
    local shortestDistance = math.huge

    for _, player in ipairs(Players:GetPlayers()) do
        local isValid, dist = IsValidTarget(player, mousePos)
        if isValid and dist < shortestDistance then
            shortestDistance = dist
            closestPlayer = player
        end
    end
    
    if closestPlayer and closestPlayer.Character then
        local targetPart = closestPlayer.Character:FindFirstChild(Rayflare.Settings.AimPart)
        if targetPart then
            local isVis = CheckVisibility(targetPart, closestPlayer.Character)
            if isVis then
                return closestPlayer
            end
        end
    end
    
    return nil
end

local function GetPredictedPosition(targetPart)
    local pos = targetPart.Position
    
    if Rayflare.Settings.Prediction.Enabled then
        local velocity = targetPart.AssemblyLinearVelocity or Vector3.zero
        local predX, predY = Rayflare.Settings.Prediction.X, Rayflare.Settings.Prediction.Y
        
        if Rayflare.Settings.Prediction.Dynamic then
            local speed = velocity.Magnitude
            local dynamicFactor = speed / 150 
            predX = math.clamp(dynamicFactor, 0.05, 0.5)
            predY = math.clamp(dynamicFactor, 0.05, 0.5)
        end
        
        pos = pos + Vector3.new(velocity.X * predX, velocity.Y * predY, velocity.Z * predX)
    end
    
    return pos
end

local lastTrigger = 0
local function CheckTriggerBot(mousePos)
    if not Rayflare.Settings.TriggerBot.Enabled then return end
    
    local shouldAim = (Rayflare.Settings.TriggerBot.TriggerMode == "Always") or Rayflare.Settings.TriggerBot.IsAiming
    if not shouldAim then return end
    
    local origin, direction
    if Rayflare.Settings.TriggerBot.Mode == "Camera" then
        local viewportSize = Camera.ViewportSize
        local ray = Camera:ViewportPointToRay(viewportSize.X / 2, viewportSize.Y / 2)
        origin = ray.Origin
        direction = ray.Direction * 1000
    elseif Rayflare.Settings.TriggerBot.Mode == "Cursor" then
        local ray = Camera:ScreenPointToRay(mousePos.X, mousePos.Y)
        origin = ray.Origin
        direction = ray.Direction * 1000
    else
        return
    end

    table.clear(sharedIgnoreList)
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and player.Character then
            table.insert(sharedIgnoreList, player.Character)
        end
    end
    
    local triggerRayParams = RaycastParams.new()
    triggerRayParams.IgnoreWater = true
    triggerRayParams.FilterType = Enum.RaycastFilterType.Include
    triggerRayParams.FilterDescendantsInstances = sharedIgnoreList

    local result = Workspace:Raycast(origin, direction, triggerRayParams)

    if result and result.Instance then
        local targetCharacter = result.Instance:FindFirstAncestorOfClass("Model")
        if targetCharacter then
            local player = Players:GetPlayerFromCharacter(targetCharacter)
            if player and player ~= LocalPlayer then
                
                if Rayflare.Settings.TriggerBot.TeamCheck.Enabled and LocalPlayer.Team and player.Team == LocalPlayer.Team then
                    return
                end

                local humanoid = targetCharacter:FindFirstChild("Humanoid")
                if humanoid and humanoid.Health > 0 then
                    local isVisible = true
                    if Rayflare.Settings.TriggerBot.WallCheck.Enabled then
                        isVisible = CheckVisibility(result.Instance, targetCharacter)
                    end
                    
                    if isVisible then
                        if tick() - lastTrigger >= Rayflare.Settings.TriggerBot.Delay then
                            lastTrigger = tick()
                            SimulateClick()
                        end
                    end
                end
            end
        end
    end
end

function Rayflare:Load()
    if self.Connections.RenderLoop then return end 
    
    self.Connections.InputBegan = UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end

        local isAimKey = (input.UserInputType == self.Settings.Trigger.TriggerKey) or (input.KeyCode == self.Settings.Trigger.TriggerKey)
        if isAimKey and self.Settings.Enabled then
            if self.Settings.Trigger.TriggerMode == "Toggle" then
                self.Settings.Trigger.IsAiming = not self.Settings.Trigger.IsAiming
            elseif self.Settings.Trigger.TriggerMode == "Hold" then
                self.Settings.Trigger.IsAiming = true
            end
        end
        
        local isTriggerBotKey = (input.UserInputType == self.Settings.TriggerBot.TriggerKey) or (input.KeyCode == self.Settings.TriggerBot.TriggerKey)
        if isTriggerBotKey and self.Settings.TriggerBot.Enabled then
            if self.Settings.TriggerBot.TriggerMode == "Toggle" then
                self.Settings.TriggerBot.IsAiming = not self.Settings.TriggerBot.IsAiming
            elseif self.Settings.TriggerBot.TriggerMode == "Hold" then
                self.Settings.TriggerBot.IsAiming = true
            end
        end
    end)

    self.Connections.InputEnded = UserInputService.InputEnded:Connect(function(input)
        local isAimKey = (input.UserInputType == self.Settings.Trigger.TriggerKey) or (input.KeyCode == self.Settings.Trigger.TriggerKey)
        if isAimKey then
            if self.Settings.Trigger.TriggerMode == "Hold" then
                self.Settings.Trigger.IsAiming = false
            end
        end
        
        local isTriggerBotKey = (input.UserInputType == self.Settings.TriggerBot.TriggerKey) or (input.KeyCode == self.Settings.TriggerBot.TriggerKey)
        if isTriggerBotKey then
            if self.Settings.TriggerBot.TriggerMode == "Hold" then
                self.Settings.TriggerBot.IsAiming = false
            end
        end
    end)

    self.Connections.RenderLoop = RunService.RenderStepped:Connect(function(deltaTime)
        -- Logical (viewport) mouse position. Drawing needs physical.
        local mousePos = UserInputService:GetMouseLocation()
        local dpiX, dpiY = GetDPIScale()

        if self.FOVCircle then
            if self.Settings.Enabled and self.Settings.FOV.Visible then
                self.FOVCircle.Visible = true
                self.FOVCircle.Transparency = 1
                -- Radius was tuned in logical space; scale to drawing pixels
                self.FOVCircle.Radius = self.Settings.FOV.Radius * dpiX
                -- Position must also be scaled into physical pixels
                self.FOVCircle.Position = Vector2.new(mousePos.X * dpiX, mousePos.Y * dpiY)
                
                if self.Settings.FOV.Chroma then
                    self.FOVCircle.Color = Color3.fromHSV(os.clock() % 5 / 5, 1, 1)
                else
                    self.FOVCircle.Color = self.Settings.FOV.Color
                end
            else
                self.FOVCircle.Visible = false
                self.FOVCircle.Radius = 0
                self.FOVCircle.Transparency = 0
                self.FOVCircle.Position = Vector2.new(-9999, -9999) 
            end
        end

        CheckTriggerBot(mousePos)

        if not self.Settings.Enabled then 
            self.CurrentTarget = nil
            self.Settings.Trigger.IsAiming = false
            self.wasAiming = false
            self.savedCameraCFrame = nil
            return 
        end

        local shouldAim = (self.Settings.Trigger.TriggerMode == "Always") or self.Settings.Trigger.IsAiming
        
        if not shouldAim then
            if self.wasAiming then
                if self.Settings.Flick.Enabled and self.savedCameraCFrame and self.Settings.AimType == "Camera" then
                    Camera.CFrame = self.savedCameraCFrame
                end
                self.wasAiming = false
                self.savedCameraCFrame = nil
            end
            
            self.CurrentTarget = nil
            return
        end

        if self.Settings.TargetLock and self.CurrentTarget then
            local isValid = IsValidTarget(self.CurrentTarget, mousePos)
            local targetPart = self.CurrentTarget.Character and self.CurrentTarget.Character:FindFirstChild(self.Settings.AimPart)
            if targetPart then
                local isVis = CheckVisibility(targetPart, self.CurrentTarget.Character)
                if not isValid or not isVis then
                    self.CurrentTarget = GetClosestTarget(mousePos)
                end
            else
                self.CurrentTarget = GetClosestTarget(mousePos)
            end
        else
            self.CurrentTarget = GetClosestTarget(mousePos)
        end
        
        if self.CurrentTarget and self.CurrentTarget.Character then
            if not self.wasAiming then
                self.savedCameraCFrame = Camera.CFrame
                self.wasAiming = true
            end
            
            local targetPart = self.CurrentTarget.Character:FindFirstChild(self.Settings.AimPart)
            if not targetPart then return end
            
            local predictedPos = GetPredictedPosition(targetPart)
            
            if self.Settings.AimType == "Camera" then
                local currentCFrame = Camera.CFrame
                local targetCFrame = CFrame.new(currentCFrame.Position, predictedPos)
                
                if self.Settings.Smoothness <= 0 then
                    Camera.CFrame = targetCFrame
                else
                    local alpha = math.clamp(1 / (self.Settings.Smoothness + 1), 0.01, 1)
                    Camera.CFrame = currentCFrame:Lerp(targetCFrame, alpha)
                end
                
            elseif self.Settings.AimType == "Cursor" then
                if mousemoverel then
                    local screenPos, onScreen = Camera:WorldToViewportPoint(predictedPos)
                    if onScreen then
                        -- Both mousePos and screenPos are logical; delta is logical.
                        local deltaX = screenPos.X - mousePos.X
                        local deltaY = screenPos.Y - mousePos.Y
                        
                        -- mousemoverel consumes PHYSICAL pixels. Convert the
                        -- logical delta into physical pixels so cursor aim
                        -- lands precisely on the target at any DPI.
                        local physDeltaX = deltaX * dpiX
                        local physDeltaY = deltaY * dpiY
                        
                        if self.Settings.Smoothness <= 0 then
                            mousemoverel(physDeltaX, physDeltaY)
                        else
                            local smoothFactor = self.Settings.Smoothness
                            local moveX = physDeltaX / smoothFactor
                            local moveY = physDeltaY / smoothFactor
                            
                            if math.abs(physDeltaX) > 0 and math.abs(physDeltaX) <= smoothFactor then moveX = physDeltaX end
                            if math.abs(physDeltaY) > 0 and math.abs(physDeltaY) <= smoothFactor then moveY = physDeltaY end
                            
                            mousemoverel(moveX, moveY)
                        end
                    end
                else
                    warn("[ Rayflare ] 'mousemoverel' is not supported by your executor. Cursor aim will not work.")
                    self.Settings.AimType = "Camera" 
                end
            end
        else
            if self.wasAiming then
                if self.Settings.Flick.Enabled and self.savedCameraCFrame and self.Settings.AimType == "Camera" then
                    Camera.CFrame = self.savedCameraCFrame
                end
                self.wasAiming = false
                self.savedCameraCFrame = nil
            end
        end
    end)
    
    print("[ Rayflare ] Engine loaded successfully.")
end

function Rayflare:Unload()
    for name, connection in pairs(self.Connections) do
        if typeof(connection) == "RBXScriptConnection" and connection.Connected then
            connection:Disconnect()
        end
    end
    self.Connections = {}
    
    if self.FOVCircle then
        self.FOVCircle:Remove()
        self.FOVCircle = nil
    end
    
    self.CurrentTarget = nil
    self.wasAiming = false
    self.savedCameraCFrame = nil
    self.Settings.Trigger.IsAiming = false
    self.Settings.TriggerBot.IsAiming = false
    print("[ Rayflare ] Engine unloaded and memory cleared.")
end

return Rayflare
