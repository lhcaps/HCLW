--[[
    InputConfig - canonical gameplay bindings and small combo timing windows.
]]

export type InputConfig = {
    movement: {
        forward: Enum.KeyCode,
        backward: Enum.KeyCode,
        left: Enum.KeyCode,
        right: Enum.KeyCode,
        sprint: Enum.KeyCode,
        jump: Enum.KeyCode,
        crouch: { Enum.KeyCode },
        dodge: Enum.KeyCode,
        shiftLock: { Enum.KeyCode },
    },
    combat: {
        primary: Enum.UserInputType,
        feint: Enum.UserInputType,
        defense: Enum.KeyCode,
        critical: Enum.KeyCode,
        interact: Enum.KeyCode,
        carry: Enum.KeyCode,
        grip: Enum.KeyCode,
        vent: Enum.KeyCode,
        comboWindowSeconds: number,
    },
    debug: {
        movementPanel: Enum.KeyCode,
        combatHud: Enum.KeyCode,
        studioPanel: Enum.KeyCode,
    },
}

local InputConfig: InputConfig = {
    movement = {
        forward = Enum.KeyCode.W,
        backward = Enum.KeyCode.S,
        left = Enum.KeyCode.A,
        right = Enum.KeyCode.D,
        sprint = Enum.KeyCode.LeftShift,
        jump = Enum.KeyCode.Space,
        crouch = { Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl },
        dodge = Enum.KeyCode.Q,
        shiftLock = { Enum.KeyCode.LeftAlt, Enum.KeyCode.RightAlt },
    },
    combat = {
        primary = Enum.UserInputType.MouseButton1,
        feint = Enum.UserInputType.MouseButton2,
        defense = Enum.KeyCode.F,
        critical = Enum.KeyCode.R,
        interact = Enum.KeyCode.E,
        carry = Enum.KeyCode.V,
        grip = Enum.KeyCode.B,
        vent = Enum.KeyCode.G,
        comboWindowSeconds = 0.18,
    },
    debug = {
        movementPanel = Enum.KeyCode.F6,
        combatHud = Enum.KeyCode.F7,
        studioPanel = Enum.KeyCode.F8,
    },
}

return InputConfig
