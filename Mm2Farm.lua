if getgenv()._ONEDEX_GUI then
    pcall(function() getgenv()._ONEDEX_GUI:Destroy() end)
end
if getgenv()._ONEDEX_SELECTOR then
    pcall(function() getgenv()._ONEDEX_SELECTOR:Destroy() end)
end

local Players    = game:GetService("Players")
local RS         = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenSvc   = game:GetService("TweenService")
local VU         = game:GetService("VirtualUser")
local CoreGui    = game:GetService("CoreGui")
local UIS        = game:GetService("UserInputService")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

local CONFIG = {
    SPEED          = 31,
    LIFT           = -4,
    PROBE_WAIT     = 0.4,
    POST_COIN_WAIT = 1.0,
    MAX_TP_DIST    = 300,
    MAX_COINS      = 40,
    BAG_UI_POLL    = 0.15,
}

local state = {
    running=false, busy=false, status="Idle",
    bag=0, probeDone=false,
    lastReset=0, lastBagRead=0,
    floatPart=nil, floatSync=nil, floatActive=false,
    activeTween=nil,
    kaStatus="-",
    mode="Ordinary",
}

local function getChar() return LP.Character end
local function getHRP() local c=getChar() return c and (c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Torso")) end
local function getHum() local c=getChar() return c and c:FindFirstChildOfClass("Humanoid") end
local function hasTool(n) local c=getChar() local bp=LP:FindFirstChild("Backpack") return (c and c:FindFirstChild(n)) or (bp and bp:FindFirstChild(n)) end

local afkConn
local function startAfk()
    if afkConn then return end
    afkConn = LP.Idled:Connect(function()
        pcall(function() VU:CaptureController() VU:ClickButton2(Vector2.new()) end)
    end)
end
local function stopAfk() if afkConn then afkConn:Disconnect() afkConn=nil end end

local function setNoclip(on)
    local c = getChar() if not c then return end
    for _, p in ipairs(c:GetDescendants()) do
        if p:IsA("BasePart") then pcall(function() p.CanCollide = not on end) end
    end
end

local function findCC()
    for _, ch in ipairs(workspace:GetChildren()) do
        if ch:IsA("Model") then
            local cc = ch:FindFirstChild("CoinContainer")
            if cc then return cc end
        end
    end
end
local function getCoins()
    local cc = findCC() if not cc then return {} end
    local out = {}
    for _, c in ipairs(cc:GetChildren()) do
        if (c.Name == "Coin_Server" or c.Name == "Coin") and c:IsA("BasePart") then out[#out+1] = c end
    end
    return out
end
local function pickNearestCoin(fromPos, maxDist)
    local best, bd = nil, maxDist or math.huge
    for _, c in ipairs(getCoins()) do
        local ok, d = pcall(function() return (c.Position - fromPos).Magnitude end)
        if ok and d < bd then bd = d; best = c end
    end
    return best, bd
end
local function inRound() return findCC() ~= nil end

local function readBagFromUI()
    local main = PG:FindFirstChild("MainGUI")
    if not main then return 0 end
    local best = 0
    for _, d in ipairs(main:GetDescendants()) do
        if d:IsA("TextLabel") or d:IsA("TextBox") then
            local text = d.Text or ""
            local v = tonumber(text:match("^(%d+)%s*/"))
                   or tonumber(text:match("^%s*(%d+)%s*$"))
            if v and v >= 0 and v <= CONFIG.MAX_COINS + 1 then
                local p = d.Parent
                for _ = 1, 6 do
                    if not p then break end
                    local n = string.lower(p.Name)
                    if n:find("coin") or n:find("bag") then
                        if v > best then best = v end
                        break
                    end
                    p = p.Parent
                end
            end
        end
    end
    return best
end

local ccConn
local function bindCC()
    if ccConn then ccConn:Disconnect() end
    local g = RS:FindFirstChild("Remotes") g = g and g:FindFirstChild("Gameplay")
    local cc = g and g:FindFirstChild("CoinCollected")
    if not cc then return end
    ccConn = cc.OnClientEvent:Connect(function(name, now)
        if name == LP.Name then state.bag = tonumber(now) or 0 end
    end)
end

local function touchPart(part, hrp)
    if not part or not part.Parent or not hrp then return end
    pcall(function()
        if firetouchinterest then
            firetouchinterest(hrp, part, 0)
            task.wait(0.01)
            firetouchinterest(hrp, part, 1)
        end
        task.defer(function() pcall(function() part:Destroy() end) end)
    end)
end

local function destroyFP()
    if state.floatPart then pcall(function() state.floatPart:Destroy() end) state.floatPart = nil end
end
local function createFP()
    destroyFP()
    local hrp = getHRP() if not hrp then return end
    local p = Instance.new("Part")
    p.Name = "ONEDEX_FloatPart"; p.Size = Vector3.one; p.Transparency = 1
    p.Anchored = true; p.CanCollide = false; p.Massless = true; p.CastShadow = false
    p.CFrame = hrp.CFrame; p.Parent = workspace
    state.floatPart = p
    return p
end
local function syncHrp()
    local hrp = getHRP(); local fp = state.floatPart
    if not hrp or not fp or not fp.Parent then return end
    local cam = workspace.CurrentCamera; local yaw = 0
    if cam then local l = cam.CFrame.LookVector yaw = math.atan2(-l.X, -l.Z) end
    hrp.CFrame = CFrame.new(fp.Position) * CFrame.Angles(math.pi/2, yaw, 0)
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
end
local function startFD()
    if state.floatActive then return end
    state.floatActive = true
    setNoclip(true)
    createFP()
    local hum = getHum() if hum then hum.PlatformStand = true hum.AutoRotate = false end
    if state.floatSync then state.floatSync:Disconnect() end
    state.floatSync = RunService.Heartbeat:Connect(syncHrp)
end
local function stopFD()
    if state.activeTween then pcall(function() state.activeTween:Cancel() end) state.activeTween = nil end
    if state.floatSync then state.floatSync:Disconnect() state.floatSync = nil end
    state.floatActive = false
    destroyFP()
    setNoclip(false)
    local hum = getHum() if hum then hum.PlatformStand = false hum.AutoRotate = true end
end

local function equipKnife()
    local char = getChar() if not char then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    local knife = char:FindFirstChild("Knife")
    if knife then return knife end
    local bp = LP:FindFirstChild("Backpack")
    local bk = bp and bp:FindFirstChild("Knife")
    if bk then
        for _ = 1, 4 do
            pcall(function() hum:EquipTool(bk) end)
            task.wait(0.03)
            knife = char:FindFirstChild("Knife")
            if knife then return knife end
        end
    end
    return nil
end

local STUD_PER_STEP = 3

local function doKillAll()
    local char = getChar() if not char then return 0 end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return 0 end
    local knife = equipKnife()
    if not knife then return 0 end
    local handle = knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart")
    local ev = knife:FindFirstChild("Events")
    local touched = ev and ev:FindFirstChild("HandleTouched")
    local killed = 0
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP and plr.Character then
            local hrp = plr.Character:FindFirstChild("HumanoidRootPart")
            local h = plr.Character:FindFirstChildOfClass("Humanoid")
            if hrp and h and h.Health > 0 then
                killed += 1
                pcall(function()
                    if handle and firetouchinterest then
                        firetouchinterest(hrp, handle, 0)
                        firetouchinterest(hrp, handle, 1)
                    end
                end)
                if touched then
                    pcall(function() touched:FireServer(hrp) end)
                    pcall(function() touched:FireServer(plr.Character) end)
                end
            end
        end
    end
    return killed
end

local function countAliveOthers()
    local n = 0
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP and plr.Character then
            local h = plr.Character:FindFirstChildOfClass("Humanoid")
            if h and h.Health > 0 then n += 1 end
        end
    end
    return n
end

local killAuraEnabled = false
local killAuraSteps = 20
local lastAuraTick = 0

local function doKillAura()
    if not killAuraEnabled then return end
    local now = tick()
    if now - lastAuraTick < 0.05 then return end
    lastAuraTick = now

    local char = LP.Character
    if not char then state.kaStatus = "no char"; return end
    local myHrp = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not myHrp or not hum or hum.Health <= 0 then state.kaStatus = "dead"; return end

    local knife = equipKnife()
    if not knife then state.kaStatus = "no knife"; return end
    local handle = knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart")
    local ev = knife:FindFirstChild("Events")
    local touched = ev and ev:FindFirstChild("HandleTouched")
    if not touched then state.kaStatus = "no remote"; return end

    local radiusStuds = killAuraSteps * STUD_PER_STEP
    local myPos = myHrp.Position
    local hit = 0

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP and plr.Character then
            local ihrp = plr.Character:FindFirstChild("HumanoidRootPart")
            local ihum = plr.Character:FindFirstChildOfClass("Humanoid")
            if ihrp and ihum and ihum.Health > 0 then
                local dist = (ihrp.Position - myPos).Magnitude
                if dist <= radiusStuds then
                    hit += 1
                    pcall(function() touched:FireServer(ihrp) end)
                    pcall(function() touched:FireServer(plr.Character) end)
                    pcall(function()
                        if handle and firetouchinterest then
                            firetouchinterest(ihrp, handle, 0)
                            firetouchinterest(ihrp, handle, 1)
                        end
                    end)
                end
            end
        end
    end
    state.kaStatus = hit > 0 and ("hit " .. hit) or "no target"
end

local function probe()
    local hrp = getHRP() if not hrp then return false end
    setNoclip(false)
    local target, dist = pickNearestCoin(hrp.Position, CONFIG.MAX_TP_DIST)
    if not target then state.status = "Probe: no coin" return false end
    state.status = string.format("Probe TP %d", math.floor(dist))
    local oldBag = state.bag
    pcall(function()
        hrp.CFrame = CFrame.new(target.Position + Vector3.new(0, 2.5, 0))
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    end)
    task.wait(CONFIG.PROBE_WAIT)
    touchPart(target, hrp)
    task.wait(0.15)
    if (not target.Parent) or (state.bag > oldBag) then
        state.probeDone = true
        state.status = "Probe OK -> fly"
        startFD()
        return true
    end
    state.status = "Probe FAIL"
    return false
end

local function flyToPart(part)
    local hrp = getHRP()
    local fp  = state.floatPart
    if not hrp or not fp or not part or not part.Parent then return false end
    local target = part.Position + Vector3.new(0, CONFIG.LIFT, 0)
    local dist = (target - fp.Position).Magnitude
    local dur  = math.max(0.05, dist / CONFIG.SPEED)
    local tw = TweenSvc:Create(fp,
        TweenInfo.new(dur, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
        { CFrame = CFrame.new(target) })
    state.activeTween = tw
    tw:Play()
    while state.running and state.floatActive and part.Parent do
        if tw.PlaybackState ~= Enum.PlaybackState.Playing then break end
        task.wait()
    end
    syncHrp()
    if part.Parent then touchPart(part, hrp) end
    state.activeTween = nil
    return true
end

local function clickPlay()
    local main = PG:FindFirstChild("MainGUI") if not main then return false end
    for _, d in ipairs(main:GetDescendants()) do
        if (d:IsA("TextButton") or d:IsA("ImageButton")) and d.Visible then
            local isPlay = false
            if d:IsA("TextButton") and string.find(string.lower(d.Text), "play") then isPlay = true end
            if string.find(string.lower(d.Name), "play") then isPlay = true end
            if isPlay then
                if getconnections then
                    local ok, conns = pcall(getconnections, d.Activated)
                    if ok and conns then
                        for _, cc in ipairs(conns) do pcall(function() cc:Fire() end) end
                        return true
                    end
                end
                if firesignal then pcall(firesignal, d.Activated) return true end
                pcall(function()
                    local pos = d.AbsolutePosition + d.AbsoluteSize / 2
                    VU:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 0)
                    task.wait(0.03)
                    VU:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 0)
                end)
                return true
            end
        end
    end
    return false
end

local function handleFullBag()
    if hasTool("Knife") and countAliveOthers() > 0 then
        state.status = "Kill All"
        doKillAll()
        task.wait(0.12)
        return
    end
    state.status = string.format("%d/%d — waiting round end", CONFIG.MAX_COINS, CONFIG.MAX_COINS)
    task.wait(0.2)
end

local function stepFarm()
    local hrp = getHRP()
    if not hrp then return end
    if not state.probeDone then probe() return end
    if not state.floatActive then startFD() return end
    local fp = state.floatPart
    if not fp or not fp.Parent then startFD() return end
    local coin, dist = pickNearestCoin(fp.Position, CONFIG.MAX_TP_DIST)
    if not coin then
        state.status = "No coins — wait"
        task.wait(0.2)
        return
    end
    state.status = string.format("Fly %d -> %d", math.floor(dist), CONFIG.SPEED)
    flyToPart(coin)
    if state.running and state.bag < CONFIG.MAX_COINS then
        local t0 = tick()
        while state.running and tick() - t0 < CONFIG.POST_COIN_WAIT do
            task.wait(0.03)
        end
    end
end

local function farmLoop()
    if state.busy then return end
    state.busy = true
    state.bag = 0
    state.probeDone = false

    while state.running do
        task.wait()
        local ok, err = pcall(function()
            if not getHRP() then
                state.status = "Dead — waiting"
                if state.floatActive then stopFD() end
                task.wait(0.25)
                return
            end
            if not inRound() then
                state.status = "Waiting round..."
                state.bag = 0
                state.probeDone = false
                if state.floatActive then stopFD() end
                clickPlay()
                task.wait(0.2)
                return
            end
            if tick() - state.lastBagRead > CONFIG.BAG_UI_POLL then
                state.lastBagRead = tick()
                local uiBag = readBagFromUI()
                if uiBag > state.bag then state.bag = uiBag end
            end
            if state.bag >= CONFIG.MAX_COINS then
                handleFullBag()
                return
            end
            stepFarm()
        end)
        if not ok then
            state.status = "Err: " .. tostring(err):sub(1, 55)
            task.wait(0.3)
        end
    end

    stopFD()
    state.status = "Idle"
    state.busy = false
end

local function stopFarm()
    state.running = false
    state.busy = false
    stopFD()
    stopAfk()
    if ccConn then ccConn:Disconnect() ccConn = nil end
end

local function startFarm()
    if state.running then stopFarm() task.wait(0.15) end
    state.running = true
    state.probeDone = false
    startAfk()
    bindCC()
    task.spawn(farmLoop)
end

local antiFlingEnabled = false

local function applyAFToChar(char)
    if not char then return end
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") and part.CanCollide then
            pcall(function() part.CanCollide = false end)
        end
    end
end

local function restoreAFChar(char)
    if not char then return end
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            pcall(function() part.CanCollide = true end)
        end
    end
end

local lastAFSweep = 0
RunService.Stepped:Connect(function()
    if not antiFlingEnabled then return end
    local now = tick()
    if now - lastAFSweep < 0.05 then return end
    lastAFSweep = now
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP and plr.Character then
            applyAFToChar(plr.Character)
        end
    end
end)

local function toggleAntiFling(on)
    antiFlingEnabled = on
    if not on then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP and plr.Character then restoreAFChar(plr.Character) end
        end
        return
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP and plr.Character then applyAFToChar(plr.Character) end
    end
end

Players.PlayerAdded:Connect(function(plr)
    if plr == LP then return end
    plr.CharacterAdded:Connect(function(c)
        task.wait(0.1)
        if antiFlingEnabled then applyAFToChar(c) end
    end)
end)
for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LP then
        plr.CharacterAdded:Connect(function(c)
            task.wait(0.1)
            if antiFlingEnabled then applyAFToChar(c) end
        end)
    end
end
LP.CharacterAdded:Connect(function()
    task.wait(0.35)
    if state.floatActive then setNoclip(true) end
    if antiFlingEnabled then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP and plr.Character then applyAFToChar(plr.Character) end
        end
    end
end)

local lastKA = 0
RunService.Stepped:Connect(function()
    if not killAuraEnabled then return end
    local now = tick()
    if now - lastKA < 0.05 then return end
    lastKA = now
    pcall(doKillAura)
end)

-- ===== SELECTOR =====
local selectorGui = Instance.new("ScreenGui")
selectorGui.Name = "ONEDEX_Selector"
selectorGui.ResetOnSpawn = false
selectorGui.IgnoreGuiInset = true
selectorGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
selectorGui.DisplayOrder = 999
selectorGui.Parent = CoreGui
getgenv()._ONEDEX_SELECTOR = selectorGui

local selFrame = Instance.new("Frame")
selFrame.Size = UDim2.new(0, 320, 0, 320)
selFrame.Position = UDim2.new(0.5, -160, 0.5, -160)
selFrame.BackgroundColor3 = Color3.fromRGB(13, 8, 22)
selFrame.BorderSizePixel = 0
selFrame.Active = true
selFrame.Parent = selectorGui

local selCorner = Instance.new("UICorner")
selCorner.CornerRadius = UDim.new(0, 12)
selCorner.Parent = selFrame

local selStroke = Instance.new("UIStroke")
selStroke.Color = Color3.fromRGB(168, 85, 247)
selStroke.Thickness = 2
selStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
selStroke.Parent = selFrame

local selStrokeGrad = Instance.new("UIGradient")
selStrokeGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 85, 247)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 20, 150))
})
selStrokeGrad.Parent = selStroke

local selBgGrad = Instance.new("UIGradient")
selBgGrad.Rotation = 90
selBgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(22, 14, 38)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 5, 15))
})
selBgGrad.Parent = selFrame

local selTitle = Instance.new("TextLabel")
selTitle.Size = UDim2.new(1, -40, 0, 45)
selTitle.Position = UDim2.new(0, 20, 0, 15)
selTitle.BackgroundTransparency = 1
selTitle.Text = "SELECT MODE"
selTitle.TextColor3 = Color3.fromRGB(168, 85, 247)
selTitle.Font = Enum.Font.GothamBlack
selTitle.TextSize = 22
selTitle.TextXAlignment = Enum.TextXAlignment.Left
selTitle.Parent = selFrame

local selTitleGrad = Instance.new("UIGradient")
selTitleGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 130, 255)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(130, 50, 255))
})
selTitleGrad.Parent = selTitle

local selSep = Instance.new("Frame")
selSep.Size = UDim2.new(1, -40, 0, 1)
selSep.Position = UDim2.new(0, 20, 0, 65)
selSep.BackgroundColor3 = Color3.fromRGB(60, 30, 90)
selSep.BorderSizePixel = 0
selSep.Parent = selFrame

local function makeOption(parent, yPos, nameText, tagText)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -40, 0, 55)
    btn.Position = UDim2.new(0, 20, 0, yPos)
    btn.BackgroundColor3 = Color3.fromRGB(18, 10, 30)
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.Parent = parent

    local bc = Instance.new("UICorner")
    bc.CornerRadius = UDim.new(0, 10)
    bc.Parent = btn

    local bs = Instance.new("UIStroke")
    bs.Color = Color3.fromRGB(80, 20, 150)
    bs.Thickness = 2
    bs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    bs.Parent = btn

    local bsGrad = Instance.new("UIGradient")
    bsGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 85, 247)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 20, 150))
    })
    bsGrad.Parent = bs

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -50, 1, 0)
    lbl.Position = UDim2.new(0, 20, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = nameText
    lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 18
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = btn

    local tag = Instance.new("TextLabel")
    tag.Size = UDim2.new(0, 80, 1, 0)
    tag.Position = UDim2.new(1, -90, 0, 0)
    tag.BackgroundTransparency = 1
    tag.Text = tagText
    tag.TextColor3 = Color3.fromRGB(168, 85, 247)
    tag.Font = Enum.Font.GothamBold
    tag.TextSize = 11
    tag.Parent = btn

    btn.MouseEnter:Connect(function()
        TweenSvc:Create(btn, TweenInfo.new(0.15), {BackgroundColor3 = Color3.fromRGB(28, 16, 45)}):Play()
    end)
    btn.MouseLeave:Connect(function()
        TweenSvc:Create(btn, TweenInfo.new(0.15), {BackgroundColor3 = Color3.fromRGB(18, 10, 30)}):Play()
    end)

    return btn
end

local btnOrdinary = makeOption(selFrame, 80, "Ordinary", "40 coins")
local btnElite    = makeOption(selFrame, 145, "Elite", "50 coins")
local btnBest     = makeOption(selFrame, 210, "Best Mod", "custom")

local selDrag = false
local selDragStart = nil
local selStartPos = nil

selFrame.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        selDrag = true
        selDragStart = input.Position
        selStartPos = selFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                selDrag = false
            end
        end)
    end
end)

UIS.InputChanged:Connect(function(input)
    if selDrag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - selDragStart
        selFrame.Position = UDim2.new(selStartPos.X.Scale, selStartPos.X.Offset + delta.X, selStartPos.Y.Scale, selStartPos.Y.Offset + delta.Y)
    end
end)

-- ===== MAIN MENU =====
local gui = Instance.new("ScreenGui")
gui.Name = "ONEDEX_Menu"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = false
gui.Parent = CoreGui
getgenv()._ONEDEX_GUI = gui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 320, 0, 420)
mainFrame.Position = UDim2.new(0.5, -160, 0.5, -210)
mainFrame.BackgroundColor3 = Color3.fromRGB(13, 8, 22)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = mainFrame

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(168, 85, 247)
stroke.Thickness = 2
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.Parent = mainFrame

local strokeGrad = Instance.new("UIGradient")
strokeGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 85, 247)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 20, 150))
})
strokeGrad.Parent = stroke

local bgGrad = Instance.new("UIGradient")
bgGrad.Rotation = 90
bgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(22, 14, 38)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 5, 15))
})
bgGrad.Parent = mainFrame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -130, 0, 40)
title.Position = UDim2.new(0, 20, 0, 10)
title.BackgroundTransparency = 1
title.Text = "Best Mod"
title.TextColor3 = Color3.fromRGB(168, 85, 247)
title.Font = Enum.Font.GothamBlack
title.TextSize = 22
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = mainFrame

local titleGrad = Instance.new("UIGradient")
titleGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 130, 255)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(130, 50, 255))
})
titleGrad.Parent = title

local modeLabel = Instance.new("TextLabel")
modeLabel.Size = UDim2.new(0, 120, 0, 40)
modeLabel.Position = UDim2.new(1, -135, 0, 10)
modeLabel.BackgroundTransparency = 1
modeLabel.Text = "Ordinary · 40"
modeLabel.TextColor3 = Color3.fromRGB(168, 85, 247)
modeLabel.Font = Enum.Font.GothamBold
modeLabel.TextSize = 12
modeLabel.TextXAlignment = Enum.TextXAlignment.Right
modeLabel.Parent = mainFrame

local sep = Instance.new("Frame")
sep.Size = UDim2.new(1, -40, 0, 1)
sep.Position = UDim2.new(0, 20, 0, 55)
sep.BackgroundColor3 = Color3.fromRGB(60, 30, 90)
sep.BorderSizePixel = 0
sep.Parent = mainFrame

local farmBtn = Instance.new("TextButton")
farmBtn.Size = UDim2.new(1, -40, 0, 55)
farmBtn.Position = UDim2.new(0, 20, 0, 70)
farmBtn.BackgroundColor3 = Color3.fromRGB(18, 10, 30)
farmBtn.BorderSizePixel = 0
farmBtn.Text = ""
farmBtn.AutoButtonColor = false
farmBtn.Parent = mainFrame

local btnCorner = Instance.new("UICorner")
btnCorner.CornerRadius = UDim.new(0, 10)
btnCorner.Parent = farmBtn

local btnStroke = Instance.new("UIStroke")
btnStroke.Color = Color3.fromRGB(168, 85, 247)
btnStroke.Thickness = 2
btnStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
btnStroke.Parent = farmBtn

local btnStrokeGrad = Instance.new("UIGradient")
btnStrokeGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 85, 247)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 20, 150))
})
btnStrokeGrad.Parent = btnStroke

local bolt = Instance.new("TextLabel")
bolt.Size = UDim2.new(0, 40, 1, 0)
bolt.Position = UDim2.new(0, 5, 0, 0)
bolt.BackgroundTransparency = 1
bolt.Text = "⚡"
bolt.TextColor3 = Color3.fromRGB(168, 85, 247)
bolt.Font = Enum.Font.GothamBold
bolt.TextSize = 26
bolt.Parent = farmBtn

local btnText = Instance.new("TextLabel")
btnText.Size = UDim2.new(1, -100, 1, 0)
btnText.Position = UDim2.new(0, 45, 0, 0)
btnText.BackgroundTransparency = 1
btnText.Text = "Farm"
btnText.TextColor3 = Color3.fromRGB(255, 255, 255)
btnText.Font = Enum.Font.GothamBold
btnText.TextSize = 22
btnText.TextXAlignment = Enum.TextXAlignment.Left
btnText.Parent = farmBtn

local arrow = Instance.new("TextLabel")
arrow.Size = UDim2.new(0, 40, 1, 0)
arrow.Position = UDim2.new(1, -45, 0, 0)
arrow.BackgroundTransparency = 1
arrow.Text = "▶"
arrow.TextColor3 = Color3.fromRGB(168, 85, 247)
arrow.Font = Enum.Font.GothamBold
arrow.TextSize = 20
arrow.Parent = farmBtn

local limitFrame = Instance.new("Frame")
limitFrame.Size = UDim2.new(1, -40, 0, 42)
limitFrame.Position = UDim2.new(0, 20, 0, 133)
limitFrame.BackgroundColor3 = Color3.fromRGB(18, 10, 30)
limitFrame.BorderSizePixel = 0
limitFrame.Parent = mainFrame

local limitCorner = Instance.new("UICorner")
limitCorner.CornerRadius = UDim.new(0, 10)
limitCorner.Parent = limitFrame

local limitStroke = Instance.new("UIStroke")
limitStroke.Color = Color3.fromRGB(60, 30, 90)
limitStroke.Thickness = 1
limitStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
limitStroke.Parent = limitFrame

local limitLabel = Instance.new("TextLabel")
limitLabel.Size = UDim2.new(1, -100, 1, 0)
limitLabel.Position = UDim2.new(0, 14, 0, 0)
limitLabel.BackgroundTransparency = 1
limitLabel.Text = "Farm limit (locked)"
limitLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
limitLabel.Font = Enum.Font.GothamMedium
limitLabel.TextSize = 13
limitLabel.TextXAlignment = Enum.TextXAlignment.Left
limitLabel.Parent = limitFrame

local limitBox = Instance.new("TextBox")
limitBox.Size = UDim2.new(0, 60, 0, 26)
limitBox.Position = UDim2.new(1, -74, 0.5, -13)
limitBox.BackgroundColor3 = Color3.fromRGB(40, 25, 60)
limitBox.BorderSizePixel = 0
limitBox.Text = tostring(CONFIG.MAX_COINS)
limitBox.TextColor3 = Color3.fromRGB(255, 255, 255)
limitBox.Font = Enum.Font.GothamBold
limitBox.TextSize = 14
limitBox.PlaceholderText = "40"
limitBox.ClearTextOnFocus = false
limitBox.Parent = limitFrame

local limitBoxCorner = Instance.new("UICorner")
limitBoxCorner.CornerRadius = UDim.new(0, 6)
limitBoxCorner.Parent = limitBox

local afBtn = Instance.new("TextButton")
afBtn.Size = UDim2.new(1, -40, 0, 42)
afBtn.Position = UDim2.new(0, 20, 0, 183)
afBtn.BackgroundColor3 = Color3.fromRGB(18, 10, 30)
afBtn.BorderSizePixel = 0
afBtn.Text = ""
afBtn.AutoButtonColor = false
afBtn.Parent = mainFrame

local afCorner = Instance.new("UICorner")
afCorner.CornerRadius = UDim.new(0, 10)
afCorner.Parent = afBtn

local afStroke = Instance.new("UIStroke")
afStroke.Color = Color3.fromRGB(80, 80, 90)
afStroke.Thickness = 2
afStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
afStroke.Parent = afBtn

local afText = Instance.new("TextLabel")
afText.Size = UDim2.new(1, -80, 1, 0)
afText.Position = UDim2.new(0, 15, 0, 0)
afText.BackgroundTransparency = 1
afText.Text = "Anti-Fling"
afText.TextColor3 = Color3.fromRGB(150, 150, 160)
afText.Font = Enum.Font.GothamMedium
afText.TextSize = 14
afText.TextXAlignment = Enum.TextXAlignment.Left
afText.Parent = afBtn

local afStatus = Instance.new("TextLabel")
afStatus.Size = UDim2.new(0, 50, 1, 0)
afStatus.Position = UDim2.new(1, -60, 0, 0)
afStatus.BackgroundTransparency = 1
afStatus.Text = "OFF"
afStatus.TextColor3 = Color3.fromRGB(255, 80, 80)
afStatus.Font = Enum.Font.GothamBold
afStatus.TextSize = 14
afStatus.Parent = afBtn

local kaBtn = Instance.new("TextButton")
kaBtn.Size = UDim2.new(1, -40, 0, 42)
kaBtn.Position = UDim2.new(0, 20, 0, 233)
kaBtn.BackgroundColor3 = Color3.fromRGB(18, 10, 30)
kaBtn.BorderSizePixel = 0
kaBtn.Text = ""
kaBtn.AutoButtonColor = false
kaBtn.Parent = mainFrame

local kaCorner = Instance.new("UICorner")
kaCorner.CornerRadius = UDim.new(0, 10)
kaCorner.Parent = kaBtn

local kaStroke = Instance.new("UIStroke")
kaStroke.Color = Color3.fromRGB(80, 80, 90)
kaStroke.Thickness = 2
kaStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
kaStroke.Parent = kaBtn

local kaText = Instance.new("TextLabel")
kaText.Size = UDim2.new(1, -80, 1, 0)
kaText.Position = UDim2.new(0, 15, 0, 0)
kaText.BackgroundTransparency = 1
kaText.Text = "Kill Aura"
kaText.TextColor3 = Color3.fromRGB(150, 150, 160)
kaText.Font = Enum.Font.GothamMedium
kaText.TextSize = 14
kaText.TextXAlignment = Enum.TextXAlignment.Left
kaText.Parent = kaBtn

local kaStatus = Instance.new("TextLabel")
kaStatus.Size = UDim2.new(0, 50, 1, 0)
kaStatus.Position = UDim2.new(1, -60, 0, 0)
kaStatus.BackgroundTransparency = 1
kaStatus.Text = "OFF"
kaStatus.TextColor3 = Color3.fromRGB(255, 80, 80)
kaStatus.Font = Enum.Font.GothamBold
kaStatus.TextSize = 14
kaStatus.Parent = kaBtn

local kaRadiusFrame = Instance.new("Frame")
kaRadiusFrame.Size = UDim2.new(1, -40, 0, 42)
kaRadiusFrame.Position = UDim2.new(0, 20, 0, 283)
kaRadiusFrame.BackgroundColor3 = Color3.fromRGB(18, 10, 30)
kaRadiusFrame.BorderSizePixel = 0
kaRadiusFrame.Parent = mainFrame

local kaRadiusCorner = Instance.new("UICorner")
kaRadiusCorner.CornerRadius = UDim.new(0, 10)
kaRadiusCorner.Parent = kaRadiusFrame

local kaRadiusStroke = Instance.new("UIStroke")
kaRadiusStroke.Color = Color3.fromRGB(60, 30, 90)
kaRadiusStroke.Thickness = 1
kaRadiusStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
kaRadiusStroke.Parent = kaRadiusFrame

local kaRadiusLabel = Instance.new("TextLabel")
kaRadiusLabel.Size = UDim2.new(1, -100, 1, 0)
kaRadiusLabel.Position = UDim2.new(0, 14, 0, 0)
kaRadiusLabel.BackgroundTransparency = 1
kaRadiusLabel.Text = "Kill Aura (steps)"
kaRadiusLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
kaRadiusLabel.Font = Enum.Font.GothamMedium
kaRadiusLabel.TextSize = 14
kaRadiusLabel.TextXAlignment = Enum.TextXAlignment.Left
kaRadiusLabel.Parent = kaRadiusFrame

local kaRadiusBox = Instance.new("TextBox")
kaRadiusBox.Size = UDim2.new(0, 70, 0, 26)
kaRadiusBox.Position = UDim2.new(1, -84, 0.5, -13)
kaRadiusBox.BackgroundColor3 = Color3.fromRGB(40, 25, 60)
kaRadiusBox.BorderSizePixel = 0
kaRadiusBox.Text = tostring(killAuraSteps)
kaRadiusBox.TextColor3 = Color3.fromRGB(255, 255, 255)
kaRadiusBox.Font = Enum.Font.GothamBold
kaRadiusBox.TextSize = 14
kaRadiusBox.PlaceholderText = "0"
kaRadiusBox.ClearTextOnFocus = false
kaRadiusBox.Parent = kaRadiusFrame

local kaRadiusBoxCorner = Instance.new("UICorner")
kaRadiusBoxCorner.CornerRadius = UDim.new(0, 6)
kaRadiusBoxCorner.Parent = kaRadiusBox

local statusText = Instance.new("TextLabel")
statusText.Size = UDim2.new(1, -40, 0, 30)
statusText.Position = UDim2.new(0, 20, 0, 335)
statusText.BackgroundTransparency = 1
statusText.Text = "Status: Idle"
statusText.TextColor3 = Color3.fromRGB(120, 100, 150)
statusText.Font = Enum.Font.GothamMedium
statusText.TextSize = 12
statusText.TextXAlignment = Enum.TextXAlignment.Left
statusText.Parent = mainFrame

local kaLogText = Instance.new("TextLabel")
kaLogText.Size = UDim2.new(1, -40, 0, 20)
kaLogText.Position = UDim2.new(0, 20, 0, 365)
kaLogText.BackgroundTransparency = 1
kaLogText.Text = "KA: -"
kaLogText.TextColor3 = Color3.fromRGB(140, 100, 200)
kaLogText.Font = Enum.Font.GothamMedium
kaLogText.TextSize = 11
kaLogText.TextXAlignment = Enum.TextXAlignment.Left
kaLogText.Parent = mainFrame

local dragging = false
local dragStart = nil
local startPos = nil

mainFrame.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = mainFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end)

UIS.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)

farmBtn.MouseButton1Click:Connect(function()
    if state.running then
        stopFarm()
        btnText.Text = "Farm"
        arrow.Text = "▶"
        TweenSvc:Create(btnStroke, TweenInfo.new(0.2), {Color = Color3.fromRGB(168, 85, 247)}):Play()
    else
        startFarm()
        btnText.Text = "Stop"
        arrow.Text = "⏹"
        TweenSvc:Create(btnStroke, TweenInfo.new(0.2), {Color = Color3.fromRGB(255, 80, 80)}):Play()
    end
end)

afBtn.MouseButton1Click:Connect(function()
    local newState = not antiFlingEnabled
    toggleAntiFling(newState)

    if newState then
        afText.TextColor3 = Color3.fromRGB(255, 255, 255)
        afStatus.Text = "ON"
        afStatus.TextColor3 = Color3.fromRGB(100, 255, 100)
        TweenSvc:Create(afStroke, TweenInfo.new(0.2), {Color = Color3.fromRGB(168, 85, 247)}):Play()
    else
        afText.TextColor3 = Color3.fromRGB(150, 150, 160)
        afStatus.Text = "OFF"
        afStatus.TextColor3 = Color3.fromRGB(255, 80, 80)
        TweenSvc:Create(afStroke, TweenInfo.new(0.2), {Color = Color3.fromRGB(80, 80, 90)}):Play()
    end
end)

kaBtn.MouseButton1Click:Connect(function()
    killAuraEnabled = not killAuraEnabled

    if killAuraEnabled then
        kaText.TextColor3 = Color3.fromRGB(255, 255, 255)
        kaStatus.Text = "ON"
        kaStatus.TextColor3 = Color3.fromRGB(100, 255, 100)
        TweenSvc:Create(kaStroke, TweenInfo.new(0.2), {Color = Color3.fromRGB(168, 85, 247)}):Play()
    else
        kaText.TextColor3 = Color3.fromRGB(150, 150, 160)
        kaStatus.Text = "OFF"
        kaStatus.TextColor3 = Color3.fromRGB(255, 80, 80)
        TweenSvc:Create(kaStroke, TweenInfo.new(0.2), {Color = Color3.fromRGB(80, 80, 90)}):Play()
    end
end)

kaRadiusBox.FocusLost:Connect(function()
    local v = tonumber(kaRadiusBox.Text)
    if v and v >= 0 then
        killAuraSteps = v
        kaRadiusBox.Text = tostring(v)
    else
        kaRadiusBox.Text = tostring(killAuraSteps)
    end
end)

limitBox.FocusLost:Connect(function()
    if not limitBox.Active then
        limitBox.Text = tostring(CONFIG.MAX_COINS)
        return
    end
    local v = tonumber(limitBox.Text)
    if v and v >= 1 then
        CONFIG.MAX_COINS = math.floor(v)
        limitBox.Text = tostring(CONFIG.MAX_COINS)
        modeLabel.Text = "Best Mod · " .. CONFIG.MAX_COINS
    else
        limitBox.Text = tostring(CONFIG.MAX_COINS)
    end
end)

task.spawn(function()
    while gui.Parent do
        pcall(function()
            if state.running then
                statusText.Text = string.format("%d/%d · %s", state.bag, CONFIG.MAX_COINS, state.status)
            else
                statusText.Text = "Status: Idle"
            end
            if killAuraEnabled then
                kaLogText.Text = "KA: " .. (state.kaStatus or "-")
            else
                kaLogText.Text = "KA: off"
            end
        end)
        task.wait(0.3)
    end
end)

local function applySelection(modeName, cap, editable)
    state.mode = modeName
    CONFIG.MAX_COINS = cap
    limitBox.Text = tostring(cap)
    modeLabel.Text = modeName .. " · " .. cap

    if editable then
        limitBox.Active = true
        limitBox.TextEditable = true
        limitBox.TextColor3 = Color3.fromRGB(255, 255, 255)
        limitBox.BackgroundColor3 = Color3.fromRGB(40, 25, 60)
        limitLabel.Text = "Choose how much to farm"
        limitLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
    else
        limitBox.Active = false
        limitBox.TextEditable = false
        limitBox.TextColor3 = Color3.fromRGB(160, 160, 180)
        limitBox.BackgroundColor3 = Color3.fromRGB(25, 15, 40)
        limitLabel.Text = "Farm limit (locked)"
        limitLabel.TextColor3 = Color3.fromRGB(140, 140, 160)
    end

    if selectorGui then
        pcall(function() selectorGui:Destroy() end)
        selectorGui = nil
        getgenv()._ONEDEX_SELECTOR = nil
    end

    gui.Enabled = true
end

btnOrdinary.MouseButton1Click:Connect(function()
    applySelection("Ordinary", 40, false)
end)
btnElite.MouseButton1Click:Connect(function()
    applySelection("Elite", 50, false)
end)
btnBest.MouseButton1Click:Connect(function()
    applySelection("Best Mod", 40, true)
end)

getgenv().ONEDEXFarm = {
    stop = stopFarm,
    autoFarmCandy = startFarm,
    killAll = doKillAll,
    antiFling = toggleAntiFling,
    killAura = function(v) killAuraEnabled = not not v end,
    setKillAuraSteps = function(n) killAuraSteps = tonumber(n) or killAuraSteps end,
    setFarmLimit = function(n) CONFIG.MAX_COINS = tonumber(n) or CONFIG.MAX_COINS end,
    state = state, config = CONFIG,
}

print("[Best Mod] loader ready — Ordinary / Elite / Best Mod")
