--[[
    DummyController — Server-side dummy enemy cho playable prototype.
    Đánh player mỗi 2 giây với attack đơn giản.
    Dùng CombatRefereeService để trigger attack thay vì trực tiếp thay đổi state.
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local Workspace = game:GetService('Workspace')

local CombatRefereeService = require(script.Parent.CombatRefereeService)

local DummyController = {}

--------------------------------------------------------------------------------
-- DUMMY CONFIG
--------------------------------------------------------------------------------

local DUMMY_ATTACK_INTERVAL = 2.0      -- đánh mỗi 2 giây
local DUMMY_ATTACK_RANGE = 8.0         -- stud
local DUMMY_STAMINA_COST = 0           -- dummy không cần stamina
local DUMMY_DAMAGE = 8                -- damage mỗi hit

--------------------------------------------------------------------------------
-- DUMMY STATE
--------------------------------------------------------------------------------

local dummyStates: { [string]: {
    characterId: string,
    lastAttackAt: number,
    currentTarget: string?,
    enabled: boolean,
} } = {}

--------------------------------------------------------------------------------
-- API
--------------------------------------------------------------------------------

function DummyController.init()
    -- Quan sát player để spawn dummy gần player
    Players.PlayerAdded:Connect(function(player)
        player.CharacterAdded:Connect(function(character)
            DummyController.spawnNearCharacter(character)
        end)
    end)

    -- Setup dummy cycle
    RunService.Heartbeat:Connect(function(deltaTime)
        DummyController.tick(deltaTime)
    end)

    print('[DummyController] Initialized')
end

function DummyController.spawnNearCharacter(playerCharacter: Model)
    task.wait(1) -- đợi character spawn xong

    local dummyName = `Dummy_{playerCharacter.Name}`

    -- Kiểm tra dummy đã có chưa
    if Workspace:FindFirstChild(dummyName) then
        return
    end

    -- Tạo dummy model đơn giản
    local dummyModel = Instance.new('Model')
    dummyModel.Name = dummyName

    local hrp = Instance.new('Part')
    hrp.Name = 'HumanoidRootPart'
    hrp.Size = Vector3.new(2, 2, 2)
    hrp.Anchored = false
    hrp.CanCollide = false
    hrp.Parent = dummyModel

    local body = Instance.new('Part')
    body.Name = 'HumanoidRootPart' -- đặt tên giống player để referee nhận diện
    body.Size = Vector3.new(2, 4, 1)
    body.Anchored = false
    body.CanCollide = true
    body.BrickColor = BrickColor.new('Bright red')
    body.Material = Enum.Material.SmoothPlastic
    body.Parent = dummyModel

    local humanoid = Instance.new('Humanoid')
    humanoid.MaxHealth = 100
    humanoid.Health = 100
    humanoid.Parent = dummyModel

    dummyModel.PrimaryPart = hrp

    -- Đặt gần player
    local playerRoot = playerCharacter:FindFirstChild('HumanoidRootPart')
    if playerRoot then
        local offset = Vector3.new(0, 0, -10) -- phía trước player 10 studs
        local dummyCFrame = playerRoot.CFrame * CFrame.new(offset)
        dummyModel:SetPrimaryPartCFrame(dummyCFrame)
    end

    dummyModel.Parent = Workspace

    -- Đăng ký với referee
    local dummyId = dummyModel.Name
    dummyStates[dummyId] = {
        characterId = dummyId,
        lastAttackAt = 0,
        currentTarget = playerCharacter.Name,
        enabled = true,
    }

    print(`[DummyController] Spawned dummy '{dummyId}' targeting '{playerCharacter.Name}'`)

    -- Theo dõi player di chuyển
    local player = Players:GetPlayerFromCharacter(playerCharacter)
    if player then
        player.CharacterRemoving:Connect(function()
            if dummyModel.Parent then
                dummyModel:Destroy()
            end
            dummyStates[dummyId] = nil
        end)
    end
end

function DummyController.tick(_deltaTime: number)
    local now = os.clock()

    for dummyId, dummyState in pairs(dummyStates) do
        if not dummyState.enabled then
            continue
        end

        local dummyCharacter = Workspace:FindFirstChild(dummyId)
        if not dummyCharacter then
            continue
        end

        local targetId = dummyState.currentTarget
        if not targetId then
            continue
        end

        local targetCharacter = Workspace:FindFirstChild(targetId)
        if not targetCharacter then
            continue
        end

        -- Kiểm tra khoảng cách
        local dummyRoot = dummyCharacter:FindFirstChild('HumanoidRootPart')
        local targetRoot = targetCharacter:FindFirstChild('HumanoidRootPart')

        if not dummyRoot or not targetRoot then
            continue
        end

        local dist = (dummyRoot.Position - targetRoot.Position).Magnitude

        -- Di chuyển dummy về phía player
        if dist > 5 then
            local direction = (targetRoot.Position - dummyRoot.Position).Unit
            local moveSpeed = 8

            dummyRoot.AssemblyLinearVelocity = Vector3.new(
                direction.X * moveSpeed,
                dummyRoot.AssemblyLinearVelocity.Y,
                direction.Z * moveSpeed
            )

            -- Quay mặt về player
            local lookCFrame = CFrame.lookAt(dummyRoot.Position, targetRoot.Position)
            dummyRoot.CFrame = lookCFrame
        else
            -- Đang trong tầm đánh — dừng lại
            dummyRoot.AssemblyLinearVelocity = Vector3.new(0, dummyRoot.AssemblyLinearVelocity.Y, 0)
        end

        -- Attack cycle
        if dist <= DUMMY_ATTACK_RANGE then
            local elapsed = now - dummyState.lastAttackAt

            if elapsed >= DUMMY_ATTACK_INTERVAL then
                dummyState.lastAttackAt = now
                DummyController.dummyAttack(dummyId, targetId)
            end
        end
    end
end

function DummyController.dummyAttack(dummyId: string, targetId: string)
    -- Dùng CombatRefereeService để trigger attack
    local success, reason = CombatRefereeService.queueSyntheticAttack(
        dummyId,
        targetId,
        'sword',    -- dummy dùng sword
        'attack'
    )

    if not success then
        print(`[DummyController] Dummy attack failed: {reason}`)
    else
        print(`[DummyController] Dummy '{dummyId}' attacking '{targetId}'`)
    end
end

function DummyController.setEnabled(dummyId: string, enabled: boolean)
    local state = dummyStates[dummyId]
    if state then
        state.enabled = enabled
    end
end

function DummyController.getState(dummyId: string)
    return dummyStates[dummyId]
end

return DummyController
