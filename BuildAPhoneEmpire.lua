--[[
    BUILD A PHONE EMPIRE  -  Script para Delta Executor
    ----------------------------------------------------
    - Menú táctil propio. No descarga ni ejecuta código de internet.
    - Botón flotante "PE": muestra u oculta el menú (se puede arrastrar).
    - Las funciones "Auto" buscan los botones del juego por su texto
      (Claim / Collect / Redeem). Si algo no responde, usa la pestaña
      "Diag" y pega en el chat lo que copia para ajustarlo.
]]

if not game:IsLoaded() then game.Loaded:Wait() end

local genv = (getgenv and getgenv()) or _G
if genv.BAPE_UNLOAD then pcall(genv.BAPE_UNLOAD) end

------------------------------------------------------------------
-- Servicios
------------------------------------------------------------------
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local VirtualUser       = game:GetService("VirtualUser")
local TeleportService   = game:GetService("TeleportService")
local HttpService       = game:GetService("HttpService")
local Lighting          = game:GetService("Lighting")
local StarterGui        = game:GetService("StarterGui")
local CoreGui           = game:GetService("CoreGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace         = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlayerGui   = LocalPlayer:WaitForChild("PlayerGui")

------------------------------------------------------------------
-- Estado y opciones
------------------------------------------------------------------
local State = { alive = true }
local Conns = {}
local UI    = {}
local Orig  = {}

local Config = {
    AutoClaim     = false,
    AutoPrompt    = false,
    InstantPrompt = false,
    AntiAFK       = true,
    AutoReconnect = true,
    Speed         = false, SpeedValue = 32,
    Jump          = false, JumpValue  = 80,
    InfJump       = false,
    Noclip        = false,
    Saver         = false, FpsCap     = 15,
    Spy           = false,
}

-- Códigos publicados por guías (algunos pueden estar vencidos)
local Codes = { "LAPTOPS", "WELCOME", "COMPANIES", "CEO", "FLAGSHIP", "MERRYXMAS", "SPOOKY" }

-- Solo se pulsan botones que EMPIEZAN con estas palabras
local ClaimWords  = { "claim", "collect", "reclam", "recog", "cobrar" }
local PromptWords = { "collect", "claim", "pick", "take", "grab", "reclam", "recog", "cobrar" }

-- Nunca se pulsa nada que contenga estas palabras (compras, vender empresa, etc.)
local BadWords = {
    "robux", "r$", "vip", "pass", "premium", "sell", "vend", "legacy", "fire", "despid",
    "discontinue", "delete", "reset", "remove", "quit", "leave", "destroy", "buy", "compr",
    "purchase", "gift", "donat", "trade", "x2", "2x", "x3", "3x", "double", "doble",
}

-- El espía se guarda entre ejecuciones para no enganchar dos veces
local Spy = genv.BAPE_SPY or { On = false, Hooked = false, Log = {} }
genv.BAPE_SPY = Spy

local C = {
    bg     = Color3.fromRGB(24, 26, 33),
    panel  = Color3.fromRGB(34, 37, 47),
    row    = Color3.fromRGB(42, 46, 58),
    accent = Color3.fromRGB(0, 150, 235),
    text   = Color3.fromRGB(235, 238, 245),
    sub    = Color3.fromRGB(150, 158, 175),
    on     = Color3.fromRGB(46, 204, 113),
    off    = Color3.fromRGB(90, 96, 112),
    danger = Color3.fromRGB(220, 70, 60),
}

------------------------------------------------------------------
-- Utilidades
------------------------------------------------------------------
local function track(conn)
    Conns[#Conns + 1] = conn
    return conn
end

local function lower(s)
    return string.lower(tostring(s or ""))
end

local function hasAny(text, words)
    text = lower(text)
    for _, w in ipairs(words) do
        if string.find(text, w, 1, true) then return true end
    end
    return false
end

local function startsWithWord(text, words)
    for _, w in ipairs(words) do
        if string.sub(text, 1, #w) == w then
            local nextc = string.sub(text, #w + 1, #w + 1)
            if nextc == "" or not string.match(nextc, "%a") then return true end
        end
    end
    return false
end

local function cleanText(s)
    s = tostring(s or "")
    s = string.gsub(s, "<[^>]+>", "")
    s = string.gsub(s, "^[^%w]+", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local function notify(title, text)
    pcall(function()
        StarterGui:SetCore("SendNotification", { Title = title, Text = text, Duration = 5 })
    end)
end

local function create(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do
        pcall(function() o[k] = v end)
    end
    if parent then o.Parent = parent end
    return o
end

local function parentGui(gui)
    local ok = false
    if gethui then
        ok = pcall(function() gui.Parent = gethui() end)
    end
    if not ok or not gui.Parent then
        ok = pcall(function() gui.Parent = CoreGui end)
    end
    if not ok or not gui.Parent then
        gui.Parent = PlayerGui
    end
end

local function isOurs(obj)
    return (UI.gui ~= nil and obj:IsDescendantOf(UI.gui))
        or (UI.blackGui ~= nil and obj:IsDescendantOf(UI.blackGui))
end

local function isShown(obj)
    local cur = obj
    while cur and cur ~= PlayerGui do
        if cur:IsA("GuiObject") then
            if not cur.Visible then return false end
        elseif cur:IsA("LayerCollector") then
            if not cur.Enabled then return false end
        end
        cur = cur.Parent
    end
    return cur == PlayerGui and obj.AbsoluteSize.X > 0 and obj.AbsoluteSize.Y > 0
end

local function isButton(o)
    return o:IsA("TextButton") or o:IsA("ImageButton")
end

local function buttonText(btn)
    local t = ""
    if btn:IsA("TextButton") then t = btn.Text end
    if cleanText(t) == "" then
        for _, d in ipairs(btn:GetDescendants()) do
            if d:IsA("TextLabel") and d.Text ~= "" then
                t = t .. " " .. d.Text
            end
        end
    end
    return cleanText(t)
end

-- Pulsa un botón del juego sin tocar la pantalla
local function pressButton(btn)
    local fired = false
    for _, name in ipairs({ "Activated", "MouseButton1Click" }) do
        local sig = btn[name]
        if firesignal then
            if pcall(firesignal, sig) then fired = true end
        end
        if not fired and getconnections then
            local ok, list = pcall(getconnections, sig)
            if ok and type(list) == "table" then
                for _, c in ipairs(list) do
                    if pcall(function() c:Fire() end) then fired = true end
                end
            end
        end
    end
    return fired
end

local function copyText(text, what)
    local setter = setclipboard or toclipboard
    if setter and pcall(setter, text) then
        notify("Diagnóstico", what .. " copiado. Pégalo en el chat.")
    else
        print(text)
        notify("Diagnóstico", "Sin portapapeles: lo imprimí en la consola.")
    end
end

local function getHum()
    local ch = LocalPlayer.Character
    return ch and ch:FindFirstChildOfClass("Humanoid")
end

local function loop(interval, fn)
    task.spawn(function()
        while State.alive do
            pcall(fn)
            task.wait(interval)
        end
    end)
end

------------------------------------------------------------------
-- Auto reclamar (botones Claim / Collect visibles)
------------------------------------------------------------------
local lastPress = setmetatable({}, { __mode = "k" })

local function claimPass()
    local n = 0
    for _, d in ipairs(PlayerGui:GetDescendants()) do
        if isButton(d) and not isOurs(d) then
            local txt = lower(buttonText(d))
            if txt ~= "" and #txt <= 30 and startsWithWord(txt, ClaimWords)
                and not hasAny(txt, BadWords) and isShown(d) then
                local now = os.clock()
                if not lastPress[d] or now - lastPress[d] > 6 then
                    lastPress[d] = now
                    if pressButton(d) then n = n + 1 end
                end
            end
        end
    end
    return n
end

------------------------------------------------------------------
-- Canjear códigos (Tienda > Códigos > "Type a code here" + "Redeem")
------------------------------------------------------------------
local function findCodeBox()
    local fallback
    for _, d in ipairs(PlayerGui:GetDescendants()) do
        if d:IsA("TextBox") and not isOurs(d) then
            local ph = lower(d.PlaceholderText)
            if string.find(ph, "code", 1, true) or string.find(ph, "codigo", 1, true)
                or string.find(ph, "código", 1, true) then
                if isShown(d) then return d end
                fallback = fallback or d
            end
        end
    end
    return fallback
end

local function findRedeemButton(box)
    local anc = box.Parent
    for _ = 1, 6 do
        if not anc or anc == PlayerGui then break end
        for _, d in ipairs(anc:GetDescendants()) do
            if isButton(d) and not isOurs(d) then
                local t = lower(buttonText(d))
                if string.find(t, "redeem", 1, true) or string.find(t, "canjear", 1, true) then
                    return d
                end
            end
        end
        anc = anc.Parent
    end
    return nil
end

local redeeming = false
local function redeemCodes()
    if redeeming then return end
    redeeming = true
    local box = findCodeBox()
    if not box then
        notify("Códigos", "No veo la caja de códigos. Abre Tienda > Códigos y vuelve a pulsar.")
        redeeming = false
        return
    end
    local btn = findRedeemButton(box)
    local tried = 0
    for _, code in ipairs(Codes) do
        if not State.alive then break end
        box.Text = code
        task.wait(0.3)
        local ok = false
        if btn then ok = pressButton(btn) end
        if not ok then
            ok = pcall(function()
                if not firesignal then error("sin firesignal") end
                firesignal(box.FocusLost, true)
            end)
        end
        if ok then tried = tried + 1 end
        task.wait(2.5)
    end
    notify("Códigos", "Probé " .. tried .. " códigos. Mira los avisos del juego para ver cuáles valieron.")
    redeeming = false
end

------------------------------------------------------------------
-- Auto interactuar (ProximityPrompts cercanos y seguros)
------------------------------------------------------------------
local Prompts = {}
local lastFire = setmetatable({}, { __mode = "k" })

task.spawn(function()
    for i, d in ipairs(Workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then Prompts[d] = true end
        if i % 3000 == 0 then task.wait() end
    end
end)
track(Workspace.DescendantAdded:Connect(function(d)
    if d:IsA("ProximityPrompt") then Prompts[d] = true end
end))
track(Workspace.DescendantRemoving:Connect(function(d)
    if Prompts[d] then Prompts[d] = nil end
end))

local function promptPos(p)
    local par = p.Parent
    if not par then return nil end
    if par:IsA("BasePart") then return par.Position end
    if par:IsA("Attachment") then return par.WorldPosition end
    if par:IsA("Model") then return par:GetPivot().Position end
    return nil
end

local function promptStep()
    if not (Config.AutoPrompt or Config.InstantPrompt) then return end
    local ch = LocalPlayer.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local list = {}
    for p in pairs(Prompts) do list[#list + 1] = p end
    for _, p in ipairs(list) do
        if p.Parent and p.Enabled then
            local pos = promptPos(p)
            if pos and (pos - hrp.Position).Magnitude <= p.MaxActivationDistance + 1 then
                if Config.InstantPrompt and p.HoldDuration > 0 then
                    p.HoldDuration = 0
                end
                if Config.AutoPrompt then
                    local txt = lower(p.ActionText .. " " .. p.ObjectText)
                    local now = os.clock()
                    if hasAny(txt, PromptWords) and not hasAny(txt, BadWords)
                        and (not lastFire[p] or now - lastFire[p] > 1.5) then
                        lastFire[p] = now
                        if fireproximityprompt then
                            pcall(fireproximityprompt, p)
                        else
                            pcall(function()
                                p:InputHoldBegin()
                                task.wait(p.HoldDuration + 0.05)
                                p:InputHoldEnd()
                            end)
                        end
                    end
                end
            end
        end
    end
end

------------------------------------------------------------------
-- Anti-AFK y auto-reconexión
------------------------------------------------------------------
track(LocalPlayer.Idled:Connect(function()
    if Config.AntiAFK then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new(0, 0))
        end)
    end
end))

task.spawn(function()
    local ok, overlay = pcall(function()
        return CoreGui:WaitForChild("RobloxPromptGui", 10):WaitForChild("promptOverlay", 10)
    end)
    if ok and overlay then
        track(overlay.ChildAdded:Connect(function(child)
            if Config.AutoReconnect and child.Name == "ErrorPrompt" then
                task.wait(3)
                pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end)
            end
        end))
    end
end)

------------------------------------------------------------------
-- Jugador
------------------------------------------------------------------
track(RunService.Heartbeat:Connect(function()
    local h = getHum()
    if not h then return end
    if Config.Speed then
        if Orig.WalkSpeed == nil then Orig.WalkSpeed = h.WalkSpeed end
        if h.WalkSpeed ~= Config.SpeedValue then h.WalkSpeed = Config.SpeedValue end
    end
    if Config.Jump then
        if Orig.JumpPower == nil then
            Orig.JumpPower = h.JumpPower
            Orig.UseJumpPower = h.UseJumpPower
        end
        if not h.UseJumpPower then h.UseJumpPower = true end
        if h.JumpPower ~= Config.JumpValue then h.JumpPower = Config.JumpValue end
    end
end))

track(UserInputService.JumpRequest:Connect(function()
    if Config.InfJump then
        local h = getHum()
        if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
    end
end))

track(RunService.Stepped:Connect(function()
    if not Config.Noclip then return end
    local ch = LocalPlayer.Character
    if not ch then return end
    for _, p in ipairs(ch:GetDescendants()) do
        if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end
    end
end))

------------------------------------------------------------------
-- Ahorro de batería, gráficos y servidores
------------------------------------------------------------------
local function applySaver(on)
    if UI.black then UI.black.Visible = on end
    pcall(function() RunService:Set3dRenderingEnabled(not on) end)
    if setfpscap then pcall(setfpscap, on and Config.FpsCap or 60) end
end

local function lowGraphics()
    pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
    pcall(function()
        Lighting.GlobalShadows = false
        for _, e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") then e.Enabled = false end
        end
    end)
    task.spawn(function()
        for i, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
                or d:IsA("Smoke") or d:IsA("Fire") or d:IsA("Sparkles") then
                pcall(function() d.Enabled = false end)
            end
            if i % 2000 == 0 then task.wait() end
        end
    end)
    notify("Gráficos", "Gráficos mínimos aplicados (reentra al juego para volver a lo normal).")
end

local function serverHop()
    notify("Servidores", "Buscando otro servidor...")
    local ok, data = pcall(function()
        local url = "https://games.roblox.com/v1/games/" .. game.PlaceId
            .. "/servers/Public?sortOrder=Asc&limit=100"
        return HttpService:JSONDecode(game:HttpGet(url))
    end)
    if not ok or type(data) ~= "table" or type(data.data) ~= "table" then
        notify("Servidores", "No pude leer la lista de servidores.")
        return
    end
    for _, s in ipairs(data.data) do
        if s.id ~= game.JobId and s.playing and s.maxPlayers and s.playing < s.maxPlayers - 1 then
            pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, s.id, LocalPlayer) end)
            return
        end
    end
    notify("Servidores", "No encontré servidores con espacio.")
end

local function rejoin()
    pcall(function()
        if #Players:GetPlayers() <= 1 then
            TeleportService:Teleport(game.PlaceId, LocalPlayer)
        else
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
        end
    end)
end

------------------------------------------------------------------
-- Diagnóstico (para ajustar el script con los nombres reales del juego)
------------------------------------------------------------------
local function dumpButtons()
    local lines = {}
    for _, d in ipairs(PlayerGui:GetDescendants()) do
        if isButton(d) and not isOurs(d) and isShown(d) then
            local path = string.gsub(d:GetFullName(), "^Players%.[^%.]+%.PlayerGui%.", "")
            lines[#lines + 1] = path .. ' | "' .. string.sub(buttonText(d), 1, 40) .. '"'
            if #lines >= 150 then break end
        end
    end
    if #lines == 0 then
        notify("Diagnóstico", "No vi botones visibles.")
        return
    end
    copyText("BOTONES VISIBLES (" .. #lines .. ")\n" .. table.concat(lines, "\n"), "Lista de botones")
end

local function dumpRemotes()
    local lines = {}
    for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
            lines[#lines + 1] = (d:IsA("RemoteEvent") and "RE " or "RF ") .. d:GetFullName()
            if #lines >= 250 then break end
        end
    end
    if #lines == 0 then
        notify("Diagnóstico", "No encontré remotes en ReplicatedStorage.")
        return
    end
    copyText("REMOTES (" .. #lines .. ")\n" .. table.concat(lines, "\n"), "Lista de remotes")
end

local function fmtArg(v, depth)
    local t = typeof(v)
    if t == "string" then
        return '"' .. string.sub(v, 1, 60) .. '"'
    elseif t == "Instance" then
        local ok, n = pcall(function() return v:GetFullName() end)
        return "<" .. (ok and n or "Instance") .. ">"
    elseif t == "table" then
        if depth >= 2 then return "{...}" end
        local parts, count = {}, 0
        for k, x in pairs(v) do
            count = count + 1
            if count > 8 then
                parts[#parts + 1] = "..."
                break
            end
            parts[#parts + 1] = "[" .. tostring(k) .. "]=" .. fmtArg(x, depth + 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return tostring(v)
end

local function installSpy()
    if Spy.Hooked then return true end
    if not (hookmetamethod and getnamecallmethod) then return false end
    local wrap = newcclosure or function(f) return f end
    local old
    old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
        local method = getnamecallmethod()
        if Spy.On and (method == "FireServer" or method == "InvokeServer") then
            local args = table.pack(...)
            local remote = self
            task.defer(function()
                pcall(function()
                    if typeof(remote) ~= "Instance" then return end
                    local parts = {}
                    for i = 1, args.n do parts[i] = fmtArg(args[i], 0) end
                    Spy.Log[#Spy.Log + 1] = method .. " " .. remote:GetFullName()
                        .. " (" .. table.concat(parts, ", ") .. ")"
                    if #Spy.Log > 300 then table.remove(Spy.Log, 1) end
                end)
            end)
        end
        return old(self, ...)
    end))
    Spy.Hooked = true
    return true
end

------------------------------------------------------------------
-- Interfaz táctil
------------------------------------------------------------------
local function makeDraggable(frame, handle)
    local dragging, dragInput, startMouse, startPos = false, nil, nil, nil
    local moved = 0
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging, dragInput = true, input
            startMouse, startPos = input.Position, frame.Position
            moved = 0
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input == dragInput
            or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = input.Position - startMouse
            moved = math.max(moved, d.Magnitude)
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
    return function() return moved > 6 end
end

local function addToggle(page, label, key, desc, onChange)
    local h = desc and 46 or 36
    local row = create("Frame", {
        Size = UDim2.new(1, -8, 0, h), BackgroundColor3 = C.row, BorderSizePixel = 0,
    }, page)
    create("UICorner", { CornerRadius = UDim.new(0, 8) }, row)
    create("TextLabel", {
        Size = UDim2.new(1, -70, 0, 18), Position = UDim2.fromOffset(10, desc and 5 or (h - 18) / 2),
        BackgroundTransparency = 1, Text = label, TextColor3 = C.text, Font = Enum.Font.GothamMedium,
        TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    }, row)
    if desc then
        create("TextLabel", {
            Size = UDim2.new(1, -70, 0, 16), Position = UDim2.fromOffset(10, 24),
            BackgroundTransparency = 1, Text = desc, TextColor3 = C.sub, Font = Enum.Font.Gotham,
            TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        }, row)
    end
    local sw = create("TextButton", {
        Size = UDim2.fromOffset(44, 22), Position = UDim2.new(1, -54, 0.5, -11), Text = "",
        AutoButtonColor = false, BackgroundColor3 = C.off, BorderSizePixel = 0,
    }, row)
    create("UICorner", { CornerRadius = UDim.new(1, 0) }, sw)
    local knob = create("Frame", {
        Size = UDim2.fromOffset(18, 18), Position = UDim2.fromOffset(2, 2),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
    }, sw)
    create("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

    local function render()
        local on = Config[key]
        sw.BackgroundColor3 = on and C.on or C.off
        knob.Position = on and UDim2.fromOffset(24, 2) or UDim2.fromOffset(2, 2)
    end
    local function set(v)
        Config[key] = v and true or false
        render()
    end
    sw.Activated:Connect(function()
        set(not Config[key])
        if onChange then task.spawn(onChange, Config[key]) end
    end)
    render()
    return set
end

local function addSlider(page, label, key, min, max, step, onChange)
    local row = create("Frame", {
        Size = UDim2.new(1, -8, 0, 46), BackgroundColor3 = C.row, BorderSizePixel = 0,
    }, page)
    create("UICorner", { CornerRadius = UDim.new(0, 8) }, row)
    local title = create("TextLabel", {
        Size = UDim2.new(1, -20, 0, 20), Position = UDim2.fromOffset(10, 4), BackgroundTransparency = 1,
        TextColor3 = C.text, Font = Enum.Font.GothamMedium, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left, Text = "",
    }, row)
    local bar = create("Frame", {
        Size = UDim2.new(1, -24, 0, 6), Position = UDim2.new(0, 12, 0, 32),
        BackgroundColor3 = C.off, BorderSizePixel = 0,
    }, row)
    create("UICorner", { CornerRadius = UDim.new(1, 0) }, bar)
    local fill = create("Frame", {
        Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, BorderSizePixel = 0,
    }, bar)
    create("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
    local hit = create("TextButton", {
        Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0.5, -14),
        BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
    }, bar)

    local function render()
        local v = Config[key]
        title.Text = label .. ": " .. tostring(v)
        fill.Size = UDim2.fromScale(math.clamp((v - min) / (max - min), 0, 1), 1)
    end
    local function setFromX(x)
        local rel = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
        local v = min + rel * (max - min)
        v = math.clamp(math.floor(v / step + 0.5) * step, min, max)
        if v ~= Config[key] then
            Config[key] = v
            render()
            if onChange then onChange(v) end
        end
    end

    local dragging, dragInput = false, nil
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging, dragInput = true, input
            page.ScrollingEnabled = false
            setFromX(input.Position.X)
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    page.ScrollingEnabled = true
                end
            end)
        end
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input == dragInput
            or input.UserInputType == Enum.UserInputType.MouseMovement) then
            setFromX(input.Position.X)
        end
    end))
    render()
end

local function addButton(page, label, callback, color)
    local b = create("TextButton", {
        Size = UDim2.new(1, -8, 0, 34), BackgroundColor3 = color or C.accent, Text = label,
        TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 13,
        AutoButtonColor = true, BorderSizePixel = 0,
    }, page)
    create("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
    b.Activated:Connect(function() task.spawn(callback) end)
    return b
end

local function addInfo(page, text)
    return create("TextLabel", {
        Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
        Text = text, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = C.sub, Font = Enum.Font.Gotham, TextSize = 12,
    }, page)
end

local function buildWindow()
    local gui = create("ScreenGui", {
        Name = "BAPE_Menu", ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
    })
    parentGui(gui)
    UI.gui = gui

    local blackGui = create("ScreenGui", {
        Name = "BAPE_Black", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 500,
    })
    parentGui(blackGui)
    UI.blackGui = blackGui
    UI.black = create("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0),
        BorderSizePixel = 0, Active = true, Visible = false,
    }, blackGui)
    create("TextLabel", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(70, 70, 70),
        Font = Enum.Font.Gotham, TextSize = 14, Text = "Modo ahorro activo\nToca PE para abrir el menú",
    }, UI.black)

    local main = create("Frame", {
        Name = "Main", Size = UDim2.fromOffset(320, 290), Position = UDim2.fromOffset(60, 40),
        BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true,
    }, gui)
    create("UICorner", { CornerRadius = UDim.new(0, 10) }, main)
    create("UIStroke", { Color = C.accent, Thickness = 1, Transparency = 0.5 }, main)

    local top = create("Frame", {
        Size = UDim2.new(1, 0, 0, 32), BackgroundColor3 = C.panel, BorderSizePixel = 0, Active = true,
    }, main)
    create("UICorner", { CornerRadius = UDim.new(0, 10) }, top)
    create("TextLabel", {
        Size = UDim2.new(1, -50, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1,
        Text = "Build a Phone Empire", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, top)
    local minBtn = create("TextButton", {
        Size = UDim2.fromOffset(28, 24), Position = UDim2.new(1, -34, 0, 4), BackgroundColor3 = C.row,
        Text = "-", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 16, BorderSizePixel = 0,
    }, top)
    create("UICorner", { CornerRadius = UDim.new(0, 6) }, minBtn)
    minBtn.Activated:Connect(function() main.Visible = false end)
    makeDraggable(main, top)

    local fab = create("TextButton", {
        Name = "Fab", Size = UDim2.fromOffset(40, 40), Position = UDim2.new(0, 10, 0.5, -20),
        BackgroundColor3 = C.accent, Text = "PE", TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold, TextSize = 14, BorderSizePixel = 0,
    }, gui)
    create("UICorner", { CornerRadius = UDim.new(1, 0) }, fab)
    local fabDragged = makeDraggable(fab, fab)
    fab.Activated:Connect(function()
        if fabDragged() then return end
        main.Visible = not main.Visible
    end)

    local tabs = create("Frame", {
        Size = UDim2.new(1, -12, 0, 28), Position = UDim2.fromOffset(6, 36), BackgroundTransparency = 1,
    }, main)
    local holder = create("Frame", {
        Size = UDim2.new(1, -12, 1, -72), Position = UDim2.fromOffset(6, 68), BackgroundTransparency = 1,
    }, main)

    local order = { "Auto", "Jugador", "Ahorro", "Diag" }
    local pages, tabBtns = {}, {}

    local function selectTab(name)
        for n, pg in pairs(pages) do pg.Visible = (n == name) end
        for n, b in pairs(tabBtns) do
            b.BackgroundColor3 = (n == name) and C.accent or C.row
            b.TextColor3 = (n == name) and Color3.new(1, 1, 1) or C.sub
        end
    end

    local function newPage(name)
        local idx = 1
        for i, n in ipairs(order) do
            if n == name then idx = i end
        end
        local btn = create("TextButton", {
            Size = UDim2.new(1 / #order, -4, 1, 0), Position = UDim2.new((idx - 1) / #order, 2, 0, 0),
            BackgroundColor3 = C.row, Text = name, TextColor3 = C.sub, Font = Enum.Font.GothamBold,
            TextSize = 12, BorderSizePixel = 0,
        }, tabs)
        create("UICorner", { CornerRadius = UDim.new(0, 6) }, btn)
        local pg = create("ScrollingFrame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Visible = false,
        }, holder)
        create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, pg)
        create("UIPadding", {
            PaddingTop = UDim.new(0, 2), PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2),
        }, pg)
        pages[name], tabBtns[name] = pg, btn
        btn.Activated:Connect(function() selectTab(name) end)
        return pg
    end

    return newPage, selectTab
end

------------------------------------------------------------------
-- Armado de pestañas
------------------------------------------------------------------
local newPage, selectTab = buildWindow()

local pgAuto   = newPage("Auto")
local pgPlayer = newPage("Jugador")
local pgSaver  = newPage("Ahorro")
local pgDiag   = newPage("Diag")

-- Auto
addToggle(pgAuto, "Auto reclamar recompensas", "AutoClaim", "Pulsa botones Claim / Collect visibles")
addButton(pgAuto, "Reclamar ahora", function()
    local n = claimPass()
    notify("Reclamar", n > 0 and ("Pulsé " .. n .. " botón(es).") or "No vi botones Claim/Collect visibles.")
end)
addButton(pgAuto, "Canjear códigos (Tienda > Códigos)", redeemCodes)
addInfo(pgAuto, "Abre la Tienda, entra en Códigos y toca el botón de arriba. Algunos códigos pueden estar vencidos.")
addToggle(pgAuto, "Auto interactuar (prompts)", "AutoPrompt", "Solo Collect / Claim / Pick cerca de ti")
addToggle(pgAuto, "Interacción instantánea", "InstantPrompt", "Quita el tiempo de mantener pulsado")
addToggle(pgAuto, "Anti-AFK", "AntiAFK", "Evita la expulsión por inactividad")
addToggle(pgAuto, "Auto-reconectar", "AutoReconnect", "Vuelve a entrar si te desconectan")

-- Jugador
addToggle(pgPlayer, "Velocidad aumentada", "Speed", nil, function(on)
    if not on then
        local h = getHum()
        if h then h.WalkSpeed = Orig.WalkSpeed or 16 end
    end
end)
addSlider(pgPlayer, "Velocidad", "SpeedValue", 16, 60, 2)
addToggle(pgPlayer, "Salto alto", "Jump", nil, function(on)
    if not on then
        local h = getHum()
        if h and Orig.JumpPower then
            h.JumpPower = Orig.JumpPower
            h.UseJumpPower = Orig.UseJumpPower
        end
    end
end)
addSlider(pgPlayer, "Fuerza de salto", "JumpValue", 50, 150, 5)
addToggle(pgPlayer, "Salto infinito", "InfJump")
addToggle(pgPlayer, "Atravesar paredes (noclip)", "Noclip")

-- Ahorro
addToggle(pgSaver, "Modo ahorro (pantalla negra)", "Saver", "Apaga el render 3D y limita los FPS", applySaver)
addSlider(pgSaver, "FPS en modo ahorro", "FpsCap", 5, 60, 5, function()
    if Config.Saver and setfpscap then pcall(setfpscap, Config.FpsCap) end
end)
addButton(pgSaver, "Gráficos mínimos", lowGraphics)
addButton(pgSaver, "Cambiar de servidor", serverHop)
addButton(pgSaver, "Reentrar al juego", rejoin)

-- Diagnóstico
addInfo(pgDiag, "Si Auto reclamar o Códigos no hacen nada, abre el menú del juego, toca 'Copiar botones visibles' y pega el resultado en el chat para ajustar los nombres exactos.")
addButton(pgDiag, "Copiar botones visibles", dumpButtons)
addButton(pgDiag, "Copiar remotes del juego", dumpRemotes)
local setSpy
setSpy = addToggle(pgDiag, "Espía de remotes", "Spy", "Guarda lo que el juego envía al servidor", function(on)
    if on and not installSpy() then
        Spy.On = false
        setSpy(false)
        notify("Espía", "Tu ejecutor no soporta hookmetamethod.")
        return
    end
    Spy.On = on
end)
addButton(pgDiag, "Copiar registro del espía", function()
    if #Spy.Log == 0 then
        notify("Espía", "El registro está vacío. Actívalo y usa el juego un momento.")
        return
    end
    copyText("REGISTRO (" .. #Spy.Log .. ")\n" .. table.concat(Spy.Log, "\n"), "Registro")
end)
addButton(pgDiag, "Limpiar registro", function() Spy.Log = {} end)

local function unload()
    State.alive = false
    for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
    pcall(function() RunService:Set3dRenderingEnabled(true) end)
    if setfpscap then pcall(setfpscap, 60) end
    local h = getHum()
    if h then
        if Orig.WalkSpeed then h.WalkSpeed = Orig.WalkSpeed end
        if Orig.JumpPower then h.JumpPower = Orig.JumpPower end
        if Orig.UseJumpPower ~= nil then h.UseJumpPower = Orig.UseJumpPower end
    end
    Spy.On = false
    if UI.gui then pcall(function() UI.gui:Destroy() end) end
    if UI.blackGui then pcall(function() UI.blackGui:Destroy() end) end
    genv.BAPE_UNLOAD = nil
end
genv.BAPE_UNLOAD = unload

addButton(pgDiag, "Cerrar script", unload, C.danger)

selectTab("Auto")

------------------------------------------------------------------
-- Bucles de fondo
------------------------------------------------------------------
loop(3, function()
    if Config.AutoClaim then claimPass() end
end)
loop(0.4, promptStep)

notify("Build a Phone Empire", "Script cargado. Toca PE para abrir o esconder el menú.")
