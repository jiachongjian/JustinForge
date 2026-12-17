-- ============================================================
-- JustinForge 模块25: 隐藏活动按钮 (HideEventButtons.lua)
-- ============================================================
-- 隐藏小地图及 Esc 系统菜单中的外部活动入口。
--
-- 小地图按钮由 ExternalEventURLMinimapButtonMixin:Refresh 控制显隐。
-- 包装实例的 Refresh，启用期间始终隐藏按钮及其特效；禁用后交还原生
-- 刷新函数，让客户端根据活动状态决定是否恢复显示。
--
-- Esc 菜单没有固定的活动按钮字段，而是在 InitButtons 中根据
-- C_ExternalEventURL.HasURL() 动态创建。使用 hooksecurefunc 在原生构建后
-- 隐藏活动按钮及新内容标记，并清除下一个按钮的分节间距。
-- 不替换 InitButtons / HasURL，也不主动调用 InitButtons 重建菜单，避免
-- 原生创建的 OnClick 闭包被插件污染，导致登出、退出等受保护回调被禁用。
-- ============================================================

local addonName, ns = ...

local L = ns.L
local Util = ns.Util

local module = ns.Module:Register({
    key            = "hideEventButtons",
    name           = L["HideEventButtons_Name"],
    description    = L["HideEventButtons_Desc"],
    defaultEnabled = true,
})

local eventFrame

local minimapButton
local minimapRefreshHook
local originalMinimapRefresh

local gameMenuFrame
local gameMenuHooked = false
local hiddenExternalEventButton
local externalEventButtonShown
local newExternalEventFrame
local newExternalEventFrameShown
local sectionButton
local sectionButtonTopPadding

-- ------------------------------------------------------------
-- 小地图活动按钮
-- ------------------------------------------------------------
local function HookMinimapButton()
    local backdrop = _G.MinimapBackdrop
    local button = backdrop and backdrop.ExternalEventURLButton
    if not button or type(button.Refresh) ~= "function" then
        return false
    end

    -- 包装仍有效时仅刷新；关闭开关会还原函数，再次启用时需重新包装。
    if minimapButton == button and button.Refresh == minimapRefreshHook then
        button:Refresh()
        return true
    end

    local originalRefresh = button.Refresh
    local function RefreshWithoutEvent(self, ...)
        if module.enabled then
            -- SetShown(false) 会触发原生 OnHide，清除小地图 inset 和特效。
            self:SetShown(false)
            if type(self.SetEffectShown) == "function" then
                self:SetEffectShown(false)
            end
            return
        end
        return originalRefresh(self, ...)
    end

    button.Refresh = RefreshWithoutEvent
    minimapButton = button
    minimapRefreshHook = RefreshWithoutEvent
    originalMinimapRefresh = originalRefresh
    button:Refresh()
    return true
end

local function RestoreMinimapButton()
    local button = minimapButton
    if not button then return end

    -- 若其它插件在本模块之后继续包装，不移除其后置包装，只通过
    -- module.enabled = false 让本层包装回落到原生实现。
    if button.Refresh == minimapRefreshHook then
        button.Refresh = originalMinimapRefresh
    end
    if type(button.Refresh) == "function" then
        button:Refresh()
    end
end

-- ------------------------------------------------------------
-- Esc 系统菜单活动按钮
-- ------------------------------------------------------------
local function ClearGameMenuFilterState()
    hiddenExternalEventButton = nil
    externalEventButtonShown = nil
    newExternalEventFrame = nil
    newExternalEventFrameShown = nil
    sectionButton = nil
    sectionButtonTopPadding = nil
end

local function RestoreGameMenuFilter()
    if hiddenExternalEventButton then
        hiddenExternalEventButton:SetShown(externalEventButtonShown)
    end
    if newExternalEventFrame then
        newExternalEventFrame:SetShown(newExternalEventFrameShown)
    end
    if sectionButton then
        sectionButton.topPadding = sectionButtonTopPadding
    end
    ClearGameMenuFilterState()
end

-- 原生 InitButtons 的后置 Hook：只修改显隐和布局属性，不触碰点击回调。
local function HideExternalEventButton(frame)
    -- 原生刚完成重建，旧按钮可能已被池复用，不能直接恢复旧状态。
    ClearGameMenuFilterState()

    local externalEventText = _G.GAMEMENU_EXTERNALEVENT
    local buttons = frame.buttons
    if not externalEventText or type(buttons) ~= "table" then return end

    for index, button in ipairs(buttons) do
        if button:GetText() == externalEventText then
            hiddenExternalEventButton = button
            externalEventButtonShown = button:IsShown()
            button:Hide()

            local newFrame = frame.NewExternalEventFrame
            if newFrame then
                newExternalEventFrame = newFrame
                newExternalEventFrameShown = newFrame:IsShown()
                newFrame:Hide()
            end

            -- AddSection 将间距存放在下一个按钮上；活动入口隐藏后无需保留。
            local nextButton = buttons[index + 1]
            if nextButton and nextButton.topPadding ~= nil then
                sectionButton = nextButton
                sectionButtonTopPadding = nextButton.topPadding
                nextButton.topPadding = nil
            end
            return
        end
    end
end

local function OnGameMenuInitButtons(frame)
    if module.enabled then
        HideExternalEventButton(frame)
    else
        ClearGameMenuFilterState()
    end
end

local function LayoutVisibleGameMenu(frame)
    if not frame or not frame:IsShown() then return end

    local layoutMixin = _G.LayoutMixin
    if layoutMixin and type(layoutMixin.OnShow) == "function" then
        layoutMixin.OnShow(frame)
    end
end

local function HookGameMenu()
    local frame = _G.GameMenuFrame
    if not frame or type(frame.InitButtons) ~= "function" then
        return false
    end

    -- 重复启用或重复事件只重刷显隐，hooksecurefunc 本身仅安装一次。
    RestoreGameMenuFilter()
    if not gameMenuHooked or gameMenuFrame ~= frame then
        gameMenuFrame = frame
        hooksecurefunc(frame, "InitButtons", OnGameMenuInitButtons)
        gameMenuHooked = true
    end
    if module.enabled then
        HideExternalEventButton(frame)
    end
    LayoutVisibleGameMenu(frame)
    return true
end

local function RestoreGameMenu()
    RestoreGameMenuFilter()
    LayoutVisibleGameMenu(gameMenuFrame)
end

local function ApplyHooks()
    local minimapReady = HookMinimapButton()
    local gameMenuReady = HookGameMenu()
    if not minimapReady or not gameMenuReady then
        Util:Debug("HideEventButtons: 活动按钮控件尚未加载，等待后续加载事件")
    end
end

-- ------------------------------------------------------------
-- 生命周期
-- ------------------------------------------------------------
function module:OnEnable()
    if not eventFrame then
        eventFrame = CreateFrame("Frame")
        eventFrame:SetScript("OnEvent", function(_, event, loadedAddon)
            if not module.enabled then return end

            if event == "PLAYER_ENTERING_WORLD"
                or loadedAddon == "Blizzard_Minimap"
                or loadedAddon == "Blizzard_GameMenu" then
                ApplyHooks()
            end
        end)
    end

    eventFrame:RegisterEvent("ADDON_LOADED")
    eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    ApplyHooks()
end

function module:OnDisable()
    if eventFrame then
        eventFrame:UnregisterAllEvents()
    end
    RestoreMinimapButton()
    RestoreGameMenu()
end
