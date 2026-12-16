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
-- C_ExternalEventURL.HasURL() 动态创建。包装 InitButtons，仅在执行原生
-- 构建期间让该查询返回 false，使活动按钮和对应分节均不参与布局，避免
-- 留下空位。查询函数在构建结束后立即恢复，不影响其它插件或点击逻辑。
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
local gameMenuInitHook
local originalGameMenuInit

local function NoExternalEventURL()
    return false
end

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
local function RefreshVisibleGameMenu(frame)
    if not frame or not frame:IsShown() then return end

    frame:InitButtons()
    -- 与原生 GameMenuFrameMixin:OnShow 一致，在重建按钮后重新布局。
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

    if gameMenuFrame == frame and frame.InitButtons == gameMenuInitHook then
        RefreshVisibleGameMenu(frame)
        return true
    end

    local originalInitButtons = frame.InitButtons
    local function InitButtonsWithoutEvent(self, ...)
        if not module.enabled then
            return originalInitButtons(self, ...)
        end

        local externalEventURL = _G.C_ExternalEventURL
        if type(externalEventURL) ~= "table" or type(externalEventURL.HasURL) ~= "function" then
            return originalInitButtons(self, ...)
        end

        -- 原生函数无返回且不会 yield；即使构建出错也必须先恢复 API。
        local originalHasURL = externalEventURL.HasURL
        externalEventURL.HasURL = NoExternalEventURL
        local ok, err = pcall(originalInitButtons, self, ...)
        externalEventURL.HasURL = originalHasURL
        if not ok then
            error(err, 0)
        end
    end

    frame.InitButtons = InitButtonsWithoutEvent
    gameMenuFrame = frame
    gameMenuInitHook = InitButtonsWithoutEvent
    originalGameMenuInit = originalInitButtons
    RefreshVisibleGameMenu(frame)
    return true
end

local function RestoreGameMenu()
    local frame = gameMenuFrame
    if not frame then return end

    if frame.InitButtons == gameMenuInitHook then
        frame.InitButtons = originalGameMenuInit
    end
    RefreshVisibleGameMenu(frame)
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
