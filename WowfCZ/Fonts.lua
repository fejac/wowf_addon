-- Stejný soubor je přibalený ke všem addonům WoWF.cz, i pro samostatný Bestiář.
local ADDON, ns = ...
local path = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\FRIZQT__.ttf"
ns.FrizQuadrataCZ = path

local fonts = WowfCZFonts
if not fonts then
    fonts = {}
    WowfCZFonts = fonts
    local function Register()
        local media = LibStub and LibStub("LibSharedMedia-3.0", true)
        if not media then return false end
        media:Register("font", "Friz Quadrata CZ", path)
        return true
    end
    if not Register() then
        local eventFrame = CreateFrame("Frame")
        eventFrame:RegisterEvent("ADDON_LOADED")
        eventFrame:SetScript("OnEvent", function(self)
            if Register() then self:UnregisterEvent("ADDON_LOADED") end
        end)
    end

    local tooltips = setmetatable({}, { __mode = "k" })
    local function Key(file)
        return type(file) == "string" and file:lower():gsub("/", "\\") or file
    end
    local function Restore(tooltip)
        for line, orig in pairs(tooltips[tooltip]) do
            if Key((line:GetFont())) == orig.applied then
                if orig.object and line.SetFontObject then line:SetFontObject(orig.object) end
                local file, size, flags = line:GetFont()
                if orig.file and (Key(file) ~= Key(orig.file) or size ~= orig.size or flags ~= orig.flags) then
                    line:SetFont(orig.file, orig.size or 12, orig.flags or "")
                end
            end
            tooltips[tooltip][line] = nil
        end
    end

    function fonts.ApplyTooltip(tooltip, font, firstLine)
        if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
        if not (tooltip.GetName and tooltip.NumLines and tooltip.HookScript) then return end
        local name = tooltip:GetName()
        if not name then return end
        local restore = tooltips[tooltip]
        if not restore then
            restore = {}
            tooltips[tooltip] = restore
            tooltip:HookScript("OnHide", Restore)
            if tooltip.HasScript and tooltip:HasScript("OnTooltipCleared") then
                tooltip:HookScript("OnTooltipCleared", Restore)
            end
        end
        local applied = Key(font)
        for i = firstLine or 1, tooltip:NumLines() do
            for _, side in ipairs({ "TextLeft", "TextRight" }) do
                local line = _G[name .. side .. i]
                if line and line.GetFont and line.SetFont then
                    local file, size, flags = line:GetFont()
                    if Key(file) ~= applied then
                        local orig = restore[line]
                        if not orig or Key(file) ~= orig.applied then
                            orig = { file = file, size = size, flags = flags,
                                     object = line.GetFontObject and line:GetFontObject() }
                        end
                        line:SetFont(font, size or 12, flags or "")
                        orig.applied = applied
                        restore[line] = orig
                    end
                end
            end
        end
    end
end

function ns.UseFrizTooltip(tooltip, firstLine)
    fonts.ApplyTooltip(tooltip, path, firstLine)
end
