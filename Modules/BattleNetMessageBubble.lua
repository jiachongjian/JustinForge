-- ============================================================
-- JustinForge 模块24: 战网好友消息气泡 (BattleNetMessageBubble.lua)
-- ============================================================
-- 收到战网好友密语时显示常驻气泡，优先使用好友备注作为显示名，并展示单行消息正文。
-- 过长正文按可用宽度以...省略；新密语会更新当前气泡，右上角按钮可手动关闭。
-- 设置页支持坐标调整及预览/取消预览，预览与真实提示共用相同样式。
-- ============================================================

local addonName, ns = ...

local L = ns.L
local Util = ns.Util

local select = select
local type = type
local pcall = pcall
local math_floor = math.floor
local IsSecretValue = _G.issecretvalue or function() return false end

local screenWidth = math_floor(UIParent:GetWidth() or 1920)
local screenHeight = math_floor(UIParent:GetHeight() or 1080)
local halfWidth = math_floor(screenWidth / 2)
local halfHeight = math_floor(screenHeight / 2)

local DEFAULT_POS_Y = 260
local BUBBLE_WIDTH = 280
local BUBBLE_HEIGHT = 64
local CONTENT_LEFT = 50
local CONTENT_RIGHT = 12
local MESSAGE_WIDTH = BUBBLE_WIDTH - CONTENT_LEFT - CONTENT_RIGHT
local TRUNCATED_SUFFIX = "..."
local BATTLENET_ICON = "Interface\\FriendsFrame\\Battlenet-BattlenetIcon"
local string_byte = string.byte
local string_find = string.find
local string_sub = string.sub

local module = ns.Module:Register({
    key            = "battleNetMessageBubble",
    name           = L["BNMB_Name"],
    description    = L["BNMB_Desc"],
    defaultEnabled = true,
    options = {
        { type = "slider", key = "posX", name = L["BNMB_PosX"], tooltip = L["BNMB_PosTip"], min = -halfWidth, max = halfWidth, step = 1, default = 0 },
        { type = "slider", key = "posY", name = L["BNMB_PosY"], tooltip = L["BNMB_PosTip"], min = -halfHeight, max = halfHeight, step = 1, default = DEFAULT_POS_Y },
        { type = "button", key = "preview", name = L["BNMB_Preview"], buttonText = L["BNMB_PreviewBtn"], tooltip = L["BNMB_PreviewTip"] },
        { type = "button", key = "stopPreview", name = L["BNMB_StopPreview"], buttonText = L["BNMB_StopPreviewBtn"], tooltip = L["BNMB_StopPreviewTip"] },
    },
})

local bubble
local previewing = false
local HideBubble
local eventFrame = CreateFrame("Frame")

local function GetOption(key)
    local db = ns.db and ns.db.profile and ns.db.profile[module.key]
    return db and db[key]
end

local function ApplyPosition()
    if not bubble then return end
    bubble:ClearAllPoints()
    bubble:SetPoint("CENTER", UIParent, "CENTER", GetOption("posX") or 0, GetOption("posY") or DEFAULT_POS_Y)
end

local function CreateBubble()
    local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:SetSize(BUBBLE_WIDTH, BUBBLE_HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel(80)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetBackdrop(BACKDROP_TOAST_12_12)

    local iconBorder = frame:CreateTexture(nil, "BACKGROUND")
    iconBorder:SetSize(40, 40)
    iconBorder:SetPoint("TOPLEFT", 4, -12)
    iconBorder:SetColorTexture(0.02, 0.20, 0.36, 1)

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(38, 38)
    icon:SetPoint("CENTER", iconBorder, "CENTER")
    icon:SetTexture(BATTLENET_ICON)

    local suffix = frame:CreateFontString(nil, "OVERLAY")
    suffix:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    suffix:SetHeight(16)
    suffix:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -25, -12)
    suffix:SetText(L["BNMB_MessageSuffix"])
    suffix:SetTextColor(0.55, 0.59, 0.62, 1)
    suffix:SetJustifyV("MIDDLE")
    suffix:SetShadowColor(0, 0, 0, 0.9)
    suffix:SetShadowOffset(1, -1)

    local name = frame:CreateFontString(nil, "OVERLAY")
    name:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    name:SetHeight(16)
    name:SetPoint("TOPLEFT", frame, "TOPLEFT", CONTENT_LEFT, -12)
    name:SetPoint("RIGHT", suffix, "LEFT", -4, 0)
    name:SetJustifyH("LEFT")
    name:SetJustifyV("MIDDLE")
    name:SetMaxLines(1)
    name:SetWordWrap(false)
    name:SetTextColor(0.51, 0.77, 1, 1)
    name:SetShadowColor(0, 0, 0, 0.9)
    name:SetShadowOffset(1, -1)
    frame.name = name

    local message = frame:CreateFontString(nil, "OVERLAY")
    message:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    message:SetHeight(16)
    message:SetPoint("TOPLEFT", frame, "TOPLEFT", CONTENT_LEFT, -34)
    message:SetWidth(MESSAGE_WIDTH)
    message:SetJustifyH("LEFT")
    message:SetJustifyV("MIDDLE")
    message:SetMaxLines(1)
    message:SetWordWrap(false)
    message:SetTextColor(0.89, 0.90, 0.91, 1)
    message:SetShadowColor(0, 0, 0, 0.9)
    message:SetShadowOffset(1, -1)
    frame.message = message

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetFrameLevel(frame:GetFrameLevel() + 10)
    close:SetScript("OnClick", function()
        HideBubble()
    end)

    local fadeIn = frame:CreateAnimationGroup()
    local alpha = fadeIn:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.2)
    alpha:SetSmoothing("OUT")
    fadeIn:SetScript("OnFinished", function()
        frame:SetAlpha(1)
    end)
    frame.fadeIn = fadeIn

    frame:Hide()
    return frame
end

local function EnsureBubble()
    if not bubble then
        bubble = CreateBubble()
    end
    ApplyPosition()
    return bubble
end

HideBubble = function()
    previewing = false
    if not bubble then return end
    bubble.fadeIn:Stop()
    bubble:SetAlpha(1)
    bubble:Hide()
end

local function IsNonEmptyText(value)
    if IsSecretValue(value) then return true end
    return type(value) == "string" and value ~= ""
end

local function SetMessageText(fontString, text)
    if not IsNonEmptyText(text) then
        fontString:SetText("")
        return
    end

    fontString:SetText(text)
    if IsSecretValue(text) or type(text) ~= "string" then return end
    if fontString:GetStringWidth() <= MESSAGE_WIDTH then return end

    if string_find(text, "|", 1, true) then
        if type(StripHyperlinks) ~= "function" then return end
        local ok, stripped = pcall(StripHyperlinks, text, false, false)
        if not ok or type(stripped) ~= "string" then return end
        text = stripped
        fontString:SetText(text)
        if fontString:GetStringWidth() <= MESSAGE_WIDTH then return end
    end

    -- 按 UTF-8 字符边界二分，避免截断中文等多字节字符。
    local boundaries = { 0 }
    local offset = 1
    local textLength = #text
    while offset <= textLength do
        local byte = string_byte(text, offset)
        local step = 1
        if byte >= 0xF0 then
            step = 4
        elseif byte >= 0xE0 then
            step = 3
        elseif byte >= 0xC0 then
            step = 2
        end
        offset = offset + step
        boundaries[#boundaries + 1] = offset - 1
    end

    local low, high = 1, #boundaries
    local bestText = TRUNCATED_SUFFIX
    while low <= high do
        local middle = math_floor((low + high) / 2)
        local candidate = string_sub(text, 1, boundaries[middle]) .. TRUNCATED_SUFFIX
        fontString:SetText(candidate)
        if fontString:GetStringWidth() <= MESSAGE_WIDTH then
            bestText = candidate
            low = middle + 1
        else
            high = middle - 1
        end
    end
    fontString:SetText(bestText)
end

local function ShowBubble(displayName, message, isPreview)
    local frame = EnsureBubble()
    previewing = isPreview and true or false
    frame.name:SetText(displayName)
    SetMessageText(frame.message, message)
    frame.fadeIn:Stop()
    frame:SetAlpha(0)
    frame:Show()
    frame.fadeIn:Play()
end

local function ResolveDisplayName(sender, accountID)
    local accountInfo
    if type(accountID) == "number" and not IsSecretValue(accountID) and accountID > 0 then
        local ok, info = pcall(C_BattleNet.GetAccountInfoByID, accountID)
        if ok then
            accountInfo = info
        end
    end

    if accountInfo then
        if IsNonEmptyText(accountInfo.note) then
            return accountInfo.note
        end
        if type(BNet_GetBNetAccountName) == "function" then
            local ok, accountName = pcall(BNet_GetBNetAccountName, accountInfo)
            if ok and IsNonEmptyText(accountName) then
                return accountName
            end
        end
        if IsNonEmptyText(accountInfo.accountName) then
            return accountInfo.accountName
        end
        if IsNonEmptyText(accountInfo.battleTag) then
            return accountInfo.battleTag
        end
    end

    if IsNonEmptyText(sender) then
        return sender
    end
    return L["BNMB_UnknownFriend"]
end

local function StartPreview()
    ShowBubble(L["BNMB_PreviewName"], L["BNMB_PreviewMessage"], true)
end

local function StopPreview()
    if previewing then
        HideBubble()
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event ~= "CHAT_MSG_BN_WHISPER" or not module.enabled then return end
    local message = select(1, ...)
    local sender = select(2, ...)
    local accountID = select(13, ...)
    ShowBubble(ResolveDisplayName(sender, accountID), message, false)
end)

function module:OnEnable()
    eventFrame:RegisterEvent("CHAT_MSG_BN_WHISPER")
    Util:Debug("BattleNetMessageBubble: 已启用")
end

function module:OnDisable()
    eventFrame:UnregisterAllEvents()
    HideBubble()
    Util:Debug("BattleNetMessageBubble: 已禁用")
end

function module:OnOptionChanged(key, value)
    if (key == "posX" or key == "posY") and bubble and bubble:IsShown() then
        ApplyPosition()
    end
end

function module:OnButtonClicked(optKey)
    if optKey == "preview" then
        StartPreview()
    elseif optKey == "stopPreview" then
        StopPreview()
    end
end
