local obj = {}
obj.__index = obj
obj.hs = hs

-- Module state
obj.isMoving = false
obj.movingTimeout = nil  -- Safety timeout timer to auto-reset isMoving

-- Constants
local APPLE_BUNDLE_ID_PREFIX = "com.apple."
local APPLE_MOUSE_OFFSET_BUNDLE_IDS = {
    -- Add non-Apple bundle IDs here when they need Apple-style drag offsets.
    "com.coteditor.CotEditor",
    "com.goodsnooze.MacWhisper"
}
local SPECIAL_MOUSE_OFFSETS = {
    -- anchor determines whether offsetX is measured inward from the left or right edge.
    { bundleID = "dev.zed.Zed", anchor = "right", offsetX = 96, offsetY = 22 },
}

local MOUSE_OFFSET_X = 5
local MOUSE_OFFSET_Y = 22
local MOUSE_OFFSET_X_APPLE = 12
local MOUSE_OFFSET_Y_APPLE = 28
local RELEASE_DELAY = 0.6
local GAP = 8
local FRAME_EQUAL_TOLERANCE = 1.5  -- Frame counts as "in" a layout when cycling layouts
local LAYOUT_SNAP_TOLERANCE = 100   -- Max per-edge drift (points) to still snap to a layout on screen moves
local MOVING_TIMEOUT_DURATION = 2.0  -- Maximum time before force-resetting isMoving

local function containsBundleID(bundleIDs, bundleID)
    for _, candidateBundleID in ipairs(bundleIDs) do
        if bundleID == candidateBundleID then
            return true
        end
    end

    return false
end

local function getSpecialMouseOffsets(bundleID)
    for _, specialOffsets in ipairs(SPECIAL_MOUSE_OFFSETS) do
        if bundleID == specialOffsets.bundleID then
            return specialOffsets
        end
    end

    return nil
end

local function getMouseClickPosition(frame, bundleID)
    if bundleID and (
        bundleID:sub(1, #APPLE_BUNDLE_ID_PREFIX) == APPLE_BUNDLE_ID_PREFIX or
        containsBundleID(APPLE_MOUSE_OFFSET_BUNDLE_IDS, bundleID)
    ) then
        return frame.x + MOUSE_OFFSET_X_APPLE, frame.y + MOUSE_OFFSET_Y_APPLE
    end

    local specialOffsets = bundleID and getSpecialMouseOffsets(bundleID) or nil
    if specialOffsets then
        local anchorX = specialOffsets.anchor == "right" and frame.x + frame.w or frame.x
        local offsetDirection = specialOffsets.anchor == "right" and -1 or 1
        return anchorX + offsetDirection * specialOffsets.offsetX, frame.y + specialOffsets.offsetY
    end

    return frame.x + MOUSE_OFFSET_X, frame.y + MOUSE_OFFSET_Y
end

-- Helper to safely reset isMoving state and cancel timeout
local function resetMovingState(self)
    if self.movingTimeout then
        self.movingTimeout:stop()
        self.movingTimeout = nil
    end
    self.isMoving = false
end

-- Helper to start moving state with safety timeout
local function startMovingState(self)
    self.isMoving = true
    -- Cancel any existing timeout
    if self.movingTimeout then
        self.movingTimeout:stop()
    end
    -- Set safety timeout to auto-reset isMoving in case of failure
    self.movingTimeout = obj.hs.timer.doAfter(MOVING_TIMEOUT_DURATION, function()
        if self.isMoving then
            obj.hs.printf("[window.lua] Safety timeout: resetting isMoving after %.1fs", MOVING_TIMEOUT_DURATION)
            self.isMoving = false
        end
        self.movingTimeout = nil
    end)
end

local function simulateKeyEvent(modifier, key, callback)
   -- Post modifier key down
   obj.hs.eventtap.event.newKeyEvent(modifier, true):post()
   obj.hs.timer.doAfter(0.02, function()
      -- Post arrow key down
      obj.hs.eventtap.event.newKeyEvent(key, true):post()
      obj.hs.timer.doAfter(0.02, function()
         -- Release arrow key, then modifier
         obj.hs.eventtap.event.newKeyEvent(key, false):post()
         obj.hs.eventtap.event.newKeyEvent(modifier, false):post()
         if callback then callback() end
      end)
   end)
end

-- Shared helper to move window across spaces using async timer chain (no blocking usleep)
local function moveWindowAcrossSpace(self, direction)
    if self.isMoving then return end
    startMovingState(self)

    -- Get current active window and make it frontmost
    local win = self.hs.window.focusedWindow()
    if not win then 
        resetMovingState(self)
        return 
    end

    -- Guard: Finder Desktop pseudo-window can be larger than the screen resolution
    local app = win:application()
    local bundleID = app and app:bundleID() or nil
    local screen = win:screen()
    local screenFrame = screen:frame()
    local winFrame = win:frame()
    if bundleID == "com.apple.finder" and 
       winFrame.w > screenFrame.w and 
       winFrame.h > screenFrame.h then
        resetMovingState(self)
        return
    end

    win:unminimize()
    win:raise()

    -- Bounds check based on direction
    local spaces = self.hs.spaces.spacesForScreen()
    local currentSpace = self.hs.spaces.focusedSpace()
    if direction == "right" then
        if currentSpace == spaces[#spaces] then
            self.hs.alert.show("Already at the rightmost desktop.")
            resetMovingState(self)
            return
        end
    else
        if currentSpace == spaces[1] then
            self.hs.alert.show("Already at the leftmost desktop.")
            resetMovingState(self)
            return
        end
    end

    -- Capture window position for drag-and-restore sequence
    local frame = win:frame()
    local clickX, clickY = getMouseClickPosition(frame, bundleID)
    local originalFrame = { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
    local clickPos = self.hs.geometry.point(clickX, clickY)
    local centerPos = self.hs.geometry.point(frame.x + frame.w/2, frame.y + frame.h/2)

    -- Forward declare step functions for async chain
    local step2_mouseDown, step3_dragWindow, step4_triggerDesktopSwitch, step5_releaseAndRestore

    -- Step 1: Move mouse to click position
    local function step1_moveMouse()
        self.hs.mouse.absolutePosition(clickPos)
        self.hs.timer.doAfter(0.02, step2_mouseDown)  -- 20ms delay
    end

    -- Step 2: Mouse down on title bar
    step2_mouseDown = function()
        self.hs.eventtap.event
          .newMouseEvent(self.hs.eventtap.event.types.leftMouseDown, clickPos)
          :post()
        self.hs.timer.doAfter(0.03, step3_dragWindow)  -- 30ms delay
    end

    -- Step 3: Drag to establish drag state (required for macOS to recognize window-move gesture)
    step3_dragWindow = function()
        -- Post a small drag event to register the drag gesture
        local adjustedPos = self.hs.geometry.point(clickPos.x + 1, clickPos.y)
        self.hs.eventtap.event
          .newMouseEvent(self.hs.eventtap.event.types.leftMouseDragged, adjustedPos)
          :setProperty(self.hs.eventtap.event.properties.mouseEventDeltaX, 1)
          :post()
        
        -- Wait for drag state to register, then trigger desktop switch
        self.hs.timer.doAfter(0.05, step4_triggerDesktopSwitch)
    end

    -- Step 4: Trigger desktop switch via keyboard shortcut
    step4_triggerDesktopSwitch = function()
        -- Yield to event loop to ensure drag is processed
        self.hs.timer.doAfter(0, function()
            local key = (direction == "right") and "right" or "left"
            -- Use async keyboard simulation to avoid blocking
            simulateKeyEvent("ctrl", key, function()
                -- Schedule release after desktop animation
                self.hs.timer.doAfter(RELEASE_DELAY, step5_releaseAndRestore)
            end)
        end)
    end

    -- Step 5: Release mouse and restore window state
    step5_releaseAndRestore = function()
        local finalPos = self.hs.mouse.absolutePosition()
        self.hs.eventtap.event
          .newMouseEvent(self.hs.eventtap.event.types.leftMouseUp, finalPos)
          :post()
        -- Restore original frame to undo the 1px drag offset
        -- Use doAfter to ensure mouse up is processed first
        self.hs.timer.doAfter(0.01, function()
            if win:isVisible() then
                win:setFrame(originalFrame)
            end
            win:raise()
            win:focus()
            self.hs.mouse.absolutePosition(centerPos)
            self.hs.timer.doAfter(0.1, function()
                resetMovingState(self)
            end)
        end)
    end

    -- Start the async sequence
    step1_moveMouse()
end

function obj:move_window_to_next_desktop()
    moveWindowAcrossSpace(self, "right")
end

function obj:move_window_to_previous_desktop()
    moveWindowAcrossSpace(self, "left")
end

-- Layouts map a screen frame to a window frame; each group is cycled by one hotkey.
local function horizontal(side, fraction)
    return function(frame)
        return {
            x = side == "left" and frame.x + GAP or frame.x + frame.w * (1 - fraction) + GAP / 2,
            y = frame.y + GAP,
            w = frame.w * fraction - GAP - GAP / 2,
            h = frame.h - 2 * GAP
        }
    end
end

local function vertical(side, fraction)
    return function(frame)
        return {
            x = frame.x + GAP,
            y = side == "up" and frame.y + GAP or frame.y + frame.h * (1 - fraction) + GAP / 2,
            w = frame.w - 2 * GAP,
            h = frame.h * fraction - GAP - GAP / 2
        }
    end
end

local LAYOUTS = {
    maximize = {
        function(frame)
            return { x = frame.x + GAP, y = frame.y + GAP, w = frame.w - 2 * GAP, h = frame.h - 2 * GAP }
        end
    },
    left = { horizontal("left", 1/2), horizontal("left", 1/3), horizontal("left", 2/3) },
    right = { horizontal("right", 1/2), horizontal("right", 1/3), horizontal("right", 2/3) },
    up = { vertical("up", 1/2), vertical("up", 1/3), vertical("up", 2/3) },
    down = { vertical("down", 1/2), vertical("down", 1/3), vertical("down", 2/3) },
}

-- Largest per-edge deviation between two frames, in points.
local function frameDistance(f1, f2)
    return math.max(
        math.abs(f1.x - f2.x),
        math.abs(f1.y - f2.y),
        math.abs(f1.w - f2.w),
        math.abs(f1.h - f2.h)
    )
end

local function areFramesEqual(f1, f2)
    return frameDistance(f1, f2) < FRAME_EQUAL_TOLERANCE
end

-- Closest layout to winFrame on screenFrame, if within tolerance.
local function findLayout(winFrame, screenFrame, tolerance)
    local bestLayout, bestDistance = nil, tolerance
    for _, group in pairs(LAYOUTS) do
        for _, layout in ipairs(group) do
            local distance = frameDistance(winFrame, layout(screenFrame))
            if distance <= bestDistance then
                bestLayout, bestDistance = layout, distance
            end
        end
    end
    return bestLayout
end

-- Moves the focused window to the adjacent screen, re-applying its layout there if it is (nearly) in one.
function obj:move_to_screen(direction)
    local win = self.hs.window.focusedWindow()
    if not win then return end

    local screen = win:screen()
    local target = direction == "east" and screen:toEast() or screen:toWest()
    if not target then return end

    local layout = findLayout(win:frame(), screen:frame(), LAYOUT_SNAP_TOLERANCE)
    if layout then
        win:setFrame(layout(target:frame()))
    else
        win:moveToScreen(target, false, true)
    end
end

function obj:resize_window(layouts)
    local win = self.hs.window.focusedWindow()
    if not win then return end

    local screen = win:screen()
    if not screen then return end

    local screenFrame = screen:frame()

    -- Calculate the target frames for the current screen
    local targetFrames = {}
    for i, layout_fn in ipairs(layouts) do
        targetFrames[i] = layout_fn(screenFrame)
    end

    local currentFrame = win:frame()

    -- Find if current window frame matches one of the layouts
    local currentLayoutIndex = -1
    for i, targetFrame in ipairs(targetFrames) do
        if areFramesEqual(currentFrame, targetFrame) then
            currentLayoutIndex = i
            break
        end
    end

    local nextFrame
    if currentLayoutIndex ~= -1 then
        -- Cycle to the next layout
        local nextLayoutIndex = (currentLayoutIndex % #targetFrames) + 1
        nextFrame = targetFrames[nextLayoutIndex]
    else
        -- Not in a known layout, so apply the first one
        nextFrame = targetFrames[1]
    end

    win:setFrame(nextFrame)
end

function obj:maximize_with_gap() self:resize_window(LAYOUTS.maximize) end
function obj:resize_left() self:resize_window(LAYOUTS.left) end
function obj:resize_right() self:resize_window(LAYOUTS.right) end
function obj:resize_up() self:resize_window(LAYOUTS.up) end
function obj:resize_down() self:resize_window(LAYOUTS.down) end

function obj:init()
    if not self.hs then
        error("Hammerspoon API not available")
        return
    end

    -- move window to next/previous desktop
    self.hs.hotkey.bind({"cmd", "ctrl"}, "i", function() self:move_window_to_next_desktop() end)
    self.hs.hotkey.bind({"cmd", "ctrl"}, "u", function() self:move_window_to_previous_desktop() end)
    -- resize window
    self.hs.hotkey.bind({"cmd", "ctrl"}, "m", function() self:maximize_with_gap() end)
    self.hs.hotkey.bind({"cmd", "ctrl"}, "h", function() self:resize_left() end)
    self.hs.hotkey.bind({"cmd", "ctrl"}, "l", function() self:resize_right() end)
    self.hs.hotkey.bind({"cmd", "ctrl"}, "k", function() self:resize_up() end)
    self.hs.hotkey.bind({"cmd", "ctrl"}, "j", function() self:resize_down() end)
    -- move window to next screen
    -- macOS window tiling (Fn+Ctrl+arrows) swallows Cmd+Ctrl+arrows before hs.hotkey sees them,
    -- so intercept them with an eventtap instead.
    local keycodes = self.hs.keycodes.map
    local screenMoves = {
        [keycodes.left] = function() self:move_to_screen("west") end,
        [keycodes.right] = function() self:move_to_screen("east") end,
    }
    self.screenMoveTap = self.hs.eventtap.new({ self.hs.eventtap.event.types.keyDown }, function(event)
        local flags = event:getFlags()
        if not (flags.cmd and flags.ctrl) or flags.alt or flags.shift then
            return false
        end
        local move = screenMoves[event:getKeyCode()]
        if not move then
            return false
        end
        move()
        return true
    end)
    self.screenMoveTap:start()
end

return obj
