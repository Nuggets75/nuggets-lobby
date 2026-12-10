-- MAUI without the engine: controls form a tree, their edges are FAF's own LazyVars, nothing is
-- drawn. Enough to run the lobby's real CreateUI and read where everything ends up.
--
--   FA_FakeUI(G, width, height)   -- before the state imports any /lua/maui file

local ENGINE_DOCS = '/tmp/fa-src/engine/User/'
local TEXTURES = '/tmp/fa-rel'

local DOCS = {
    CMauiControl = 'control_methods', CMauiBitmap = 'bitmap_methods', CMauiBorder = 'border_methods',
    CMauiCursor = 'cursor_methods', CMauiEdit = 'edit_methods', CMauiFrame = 'frame_methods',
    CMauiGroup = 'group_methods', CMauiHistogram = 'histogram_methods', CMauiItemList = 'item_list_methods',
    CMauiLuaDragger = 'dragger_methods', CMauiMesh = 'mesh_methods', CMauiMovie = 'movie_methods',
    CMauiScrollbar = 'scrollbar_methods', CMauiText = 'text_methods', CUIMapPreview = 'ui_map_preview_methods',
    CUIWorldMesh = 'world_mesh_methods', CUIWorldView = 'world_view_methods', CLobby = 'lobby_methods',
    CDiscoveryService = 'discovery_service_methods',
}

-- texture path (lower case) -> file, for the dimensions in DDS headers
local texIndex = nil
local function TextureFile(path)
    if not texIndex then
        texIndex = {}
        local p = io.popen('cd ' .. TEXTURES .. ' && find textures -type f -iname "*.dds"')
        for line in p:lines() do texIndex['/' .. string.lower(line)] = TEXTURES .. '/' .. line end
        p:close()
    end
    return texIndex[string.lower(path or '')]
end

local dimCache = {}
function FA_TextureDims(path)
    if type(path) ~= 'string' then return nil end
    local c = dimCache[path]
    if c then return c[1], c[2] end
    local file = TextureFile(path)
    local w, h = nil, nil
    if file then
        local f = io.open(file, 'rb')
        local head = f:read(20)
        f:close()
        local function U32(s, i)
            local a, b, c2, d = string.byte(s, i, i + 3)
            return a + b * 256 + c2 * 65536 + d * 16777216
        end
        if head and string.sub(head, 1, 4) == 'DDS ' then
            h = U32(head, 13)
            w = U32(head, 17)
        end
    end
    dimCache[path] = { w, h }
    return w, h
end

local function MethodNames(class)
    local names = {}
    local f = io.open(ENGINE_DOCS .. class .. '.lua')
    if not f then return names end
    for line in f:lines() do
        local name = string.match(line, '^function ' .. class .. '[:%.]([%w_]+)')
        if name then table.insert(names, name) end
    end
    f:close()
    return names
end

function FA_FakeUI(G, W, H)
    -- textures are files too (uiutil's UIFile looks for the skin's copy)
    local diskInfo = G.DiskGetFileInfo
    G.DiskGetFileInfo = function(path)
        if TextureFile(path) then return { SizeBytes = 1, IsFolder = false, IsReadOnly = false } end
        return diskInfo(path)
    end
    local moho = {}
    for class, tname in pairs(DOCS) do
        local t = {}
        for _, name in ipairs(MethodNames(class)) do
            t[name] = function() return nil end
        end
        -- engine method tables carry their own metatable; a plain table would look like a
        -- simple class to class.lua (FA gives every plain table the same default metatable)
        setmetatable(t, { __moho = tname })
        moho[tname] = t
    end
    setmetatable(moho, { __index = function(t, k)
        local v = setmetatable({}, { __moho = k })
        rawset(t, k, v)
        return v
    end })
    G.moho = moho
    G.FA_CONTROLS = {}
    local LazyVar = nil
    local function LV()
        if not LazyVar then LazyVar = G.import('/lua/lazyvar.lua') end
        return LazyVar
    end

    local nextId = 0
    local function Create(self, parent, kind)
        nextId = nextId + 1
        local fc = { id = nextId, parent = parent, children = {}, hidden = false, kind = kind,
                     hit = true, alpha = 1, name = kind }
        if rawget(_G, "TRACE_CREATE") then fc.created = debug.traceback("", 2) end
        rawset(self, "_fc", fc)
        local L = LV()
        for _, k in ipairs({ 'Left', 'Top', 'Right', 'Bottom', 'Width', 'Height', 'Depth' }) do
            self[k] = L.Create()
        end
        if kind == 'Text' or kind == 'Edit' or kind == 'ItemList' then
            self.FontAscent = L.Create(0)
            self.FontDescent = L.Create(0)
            self.FontExternalLeading = L.Create(0)
            self.TextAdvance = L.Create(0)
        end
        if kind == 'Bitmap' or kind == 'MapPreview' or kind == 'Border' then
            self.BitmapWidth = L.Create(0)
            self.BitmapHeight = L.Create(0)
        end
        if parent and rawget(parent, '_fc') then table.insert(parent._fc.children, self) end
        table.insert(G.FA_CONTROLS, self)
        if self.OnInit then self:OnInit() end
        if parent == nil then self.Depth:Set(0) end
    end

    local C = moho.control_methods
    function C:GetParent() return self._fc.parent end
    -- moves the control (and what is under it) to another parent, as the engine does
    function C:SetParent(parent)
        local old = self._fc.parent
        if old and rawget(old, '_fc') then
            for i, child in ipairs(old._fc.children) do
                if child == self then table.remove(old._fc.children, i) break end
            end
        end
        self._fc.parent = parent
        if parent and rawget(parent, '_fc') then table.insert(parent._fc.children, self) end
    end
    function C:Destroy()
        if rawget(self, '_destroyed') then return end
        rawset(self, '_destroyed', true)
        for _, child in ipairs(self._fc.children) do child:Destroy() end
        if self.OnDestroy then self:OnDestroy() end
    end
    function C:ClearChildren()
        for _, child in ipairs(self._fc.children) do child:Destroy() end
        self._fc.children = {}
    end
    -- Moho: hiding or showing a control does the same to everything under it; a control whose
    -- OnHide returns true keeps its state, and its children are left alone
    -- (FA_NO_PROPAGATE = the old flat behaviour)
    local function SetHiddenTree(c, hidden)
        if c.OnHide and c:OnHide(hidden) == true then return end
        c._fc.hidden = hidden
        if not rawget(_G, 'FA_NO_PROPAGATE') then
            for _, child in ipairs(c._fc.children) do
                if not rawget(child, '_destroyed') then SetHiddenTree(child, hidden) end
            end
        end
    end
    function C:SetHidden(hidden)
        SetHiddenTree(self, hidden and true or false)
    end
    function C:Hide() self:SetHidden(true) end
    function C:Show() self:SetHidden(false) end
    function C:IsHidden() return self._fc.hidden end
    function C:DisableHitTest() self._fc.hit = false end
    function C:EnableHitTest() self._fc.hit = true end
    function C:IsHitTestDisabled() return not self._fc.hit end
    function C:SetAlpha(a) self._fc.alpha = a end
    function C:GetAlpha() return self._fc.alpha end
    function C:SetName(n) self._fc.name = n end
    function C:GetName() return self._fc.name end
    function C:GetRootFrame() return G.FA_ROOT end
    function C:HitTest(x, y)
        return x >= self.Left() and x < self.Right() and y >= self.Top() and y < self.Bottom()
    end
    function C:SetNeedsFrameUpdate(on) self._fc.frameUpdate = on end
    -- the engine's one keyboard focus (faf-re MAUI_SetKeyboardFocus)
    function C:AcquireKeyboardFocus(all) FA_SetKeyboardFocus(G, self) end
    function C:AbandonKeyboardFocus() if rawget(G, 'FA_KEYBOARD') == self then FA_SetKeyboardFocus(G, nil) end end
    function C:ApplyFunction(fn)
        fn(self)
        for _, child in ipairs(self._fc.children) do child:ApplyFunction(fn) end
    end
    function C:GetCurrentFocusControl() return nil end

    local T = moho.text_methods
    function T:SetNewFont(family, size)
        self._fc.font = family
        self._fc.size = size or 12
        self.FontAscent:Set(math.floor(self._fc.size * 0.905 + 0.5))
        self.FontDescent:Set(math.floor(self._fc.size * 0.212 + 0.5))
        self.FontExternalLeading:Set(math.floor(self._fc.size * 0.033 + 0.5))
        self.TextAdvance:Set(math.floor(string.len(self._fc.text or '') * self._fc.size * 0.5))
    end
    function T:SetText(text)
        self._fc.text = tostring(text or '')
        -- a float shown as text: 0.1 is 0.10000000149012 in FA
        if string.find(self._fc.text, '%d%.%d%d%d%d%d') then
            FA_UGLY_NUMBERS = FA_UGLY_NUMBERS or {}
            table.insert(FA_UGLY_NUMBERS, self._fc.text)
        end
        self.TextAdvance:Set(math.floor(string.len(self._fc.text) * (self._fc.size or 12) * 0.5))
    end
    function T:GetText() return self._fc.text or '' end
    function T:SetNewColor(c) self._fc.color = c end
    function T:SetDropShadow(b) self._fc.shadow = b end
    function T:GetStringAdvance(s) return string.len(s or '') * (self._fc.size or 12) * 0.5 end

    local E = moho.edit_methods
    function E:SetText(text) self._fc.text = tostring(text or '') end
    function E:GetText() return self._fc.text or '' end
    function E:SetNewFont(family, size)
        self._fc.size = size or 12
        self.FontAscent:Set(math.floor(self._fc.size * 0.905 + 0.5))
        self.FontDescent:Set(math.floor(self._fc.size * 0.212 + 0.5))
        self.FontExternalLeading:Set(0)
    end
    function E:GetMaxChars() return self._fc.max or 200 end
    function E:SetMaxChars(n) self._fc.max = n end
    function E:GetFontHeight() return self._fc.size or 12 end
    function E:AcquireFocus() FA_SetKeyboardFocus(G, self) end
    function E:AbandonFocus() if rawget(G, 'FA_KEYBOARD') == self then FA_SetKeyboardFocus(G, nil) end end

    local B = moho.bitmap_methods
    function B:SetNewTexture(filename, border)
        local f = filename
        if type(f) == 'table' then f = f[1] end
        self._fc.texture = f
        self._fc.color = nil
        local w, h = FA_TextureDims(f)
        self.BitmapWidth:Set(w or 16)
        self.BitmapHeight:Set(h or 16)
    end
    function B:InternalSetSolidColor(color)
        self._fc.color = color
        self._fc.texture = nil
        self.BitmapWidth:Set(1)
        self.BitmapHeight:Set(1)
    end
    function B:SetUV(u0, v0, u1, v1) self._fc.uv = { u0, v0, u1, v1 } end
    function B:GetNumFrames() return 1 end

    local IL = moho.item_list_methods
    function IL:AddItem(s) self._fc.items = self._fc.items or {}; table.insert(self._fc.items, s) end
    function IL:DeleteAllItems() self._fc.items = {} end
    function IL:DeleteItem(i) if self._fc.items then table.remove(self._fc.items, i + 1) end end
    function IL:GetItemCount() return table.getn(self._fc.items or {}) end
    function IL:GetItem(i) return (self._fc.items or {})[i + 1] end
    function IL:ModifyItem(i, s) if self._fc.items then self._fc.items[i + 1] = s end end
    function IL:GetSelection() return self._fc.sel or -1 end
    function IL:SetSelection(i) self._fc.sel = i end
    function IL:GetRowHeight() return 16 end
    function IL:GetStringAdvance(s) return string.len(s or '') * (self._fc.size or 12) * 0.5 end
    function IL:NeedsScrollBar() return false end
    function IL:SetNewFont(family, size)
        self._fc.size = size or 12
        self.FontAscent:Set(math.floor(self._fc.size * 0.905 + 0.5))
        self.FontDescent:Set(math.floor(self._fc.size * 0.212 + 0.5))
        self.FontExternalLeading:Set(0)
    end

    local MP = moho.ui_map_preview_methods
    -- the engine: false when there is no such texture (a map's preview = '' falls back to the map)
    function MP:SetTexture(path) if path == nil or path == '' then return false end self._fc.texture = path return true end
    function MP:SetTextureFromMap(path) self._fc.texture = path return true end
    function MP:ClearTexture() self._fc.texture = nil end

    local FR = moho.frame_methods
    -- the engine: the highest depth of any control on screen
    function FR:GetTopmostDepth()
        local top = 100000
        for _, c in ipairs(G.FA_CONTROLS) do
            if not rawget(c, '_destroyed') and c ~= self then
                local ok, d = pcall(function() return c.Depth() end)
                if ok and type(d) == 'number' and d > top and d < 1000000000 then top = d end
            end
        end
        return top
    end

    local LB = moho.lobby_methods
    function LB:IsHost() return self._host end
    function LB:GetLocalPlayerID() return self._id end
    function LB:GetLocalPlayerName() return self._name end
    function LB:GetPeers() return {} end
    function LB:GetPeer(id) return nil end
    function LB:SendData(id, data) table.insert(self._sent, { to = id, data = data }) end
    function LB:BroadcastData(data) table.insert(self._sent, { to = 'all', data = data }) end
    function LB:MakeValidPlayerName(id, name) return name end
    function LB:MakeValidGameName(name) return name end
    function LB:HostGame() self._host = true end
    function LB:GetLocalPort() return 15000 end

    local function Creator(kind)
        return function(self, parent) Create(self, parent, kind) end
    end
    G.InternalCreateGroup = Creator('Group')
    G.InternalCreateBitmap = Creator('Bitmap')
    G.InternalCreateText = Creator('Text')
    G.InternalCreateEdit = Creator('Edit')
    G.InternalCreateItemList = Creator('ItemList')
    G.InternalCreateScrollbar = function(self, parent, axis) Create(self, parent, 'Scrollbar') end
    G.InternalCreateBorder = Creator('Border')
    G.InternalCreateDragger = function(self) rawset(self, '_fc', { children = {} }) end
    G.InternalCreateHistogram = Creator('Histogram')
    G.InternalCreateMovie = Creator('Movie')
    G.InternalCreateMesh = Creator('Mesh')
    G.InternalCreateMapPreview = Creator('MapPreview')
    G.InternalCreateWorldMesh = Creator('WorldMesh')
    G.InternalCreateFrame = Creator('Frame')
    G.InternalCreateLobby = function(class, protocol, port, maxConn, name, uid, nat)
        local obj = { _host = false, _id = 'peer-' .. name, _name = name, _sent = {} }
        setmetatable(obj, class)
        return obj
    end
    G.GetTextureDimensions = function(path)
        if type(path) == 'function' then path = path() end
        return FA_TextureDims(path)
    end

    -- the engine's method tables share the base class's functions: no ambiguity for class.lua
    for tname, t in pairs(moho) do
        if t ~= C then
            for name in pairs(t) do
                if C[name] ~= nil then t[name] = C[name] end
            end
        end
    end

    -- control methods are engine functions too
    for tname, t in pairs(moho) do
        for name, fn in pairs(t) do
            if type(fn) == 'function' then rawset(t, name, FA_GuardFunction(tname .. '.' .. name, fn)) end
        end
    end
    -- the root frame: a Frame control at the screen's size
    local Frame = G.import('/lua/maui/frame.lua').Frame
    local root = Frame()
    root.Left:Set(0)
    root.Top:Set(0)
    root.Width:Set(W)
    root.Height:Set(H)
    root.Right:Set(W)
    root.Bottom:Set(H)
    root.Depth:Set(0)
    G.FA_ROOT = root
    G.GetFrame = function(i) return root end
    FA_GuardEngine(G)
    return root
end

--- every live control as { kind, name, x, y, w, h, depth, hidden (incl. a hidden ancestor), ... }
function FA_Snapshot(G)
    local list = {}
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') then
            -- Moho: a control's own hidden state decides (a child shown under a hidden parent is
            -- drawn; hiding or showing a parent sets its whole subtree, see SetHidden)
            local hidden = c._fc.hidden
            if rawget(_G, 'FA_ANCESTOR_HIDE') then
                local p = c
                while p do
                    if rawget(p, '_fc') and p._fc.hidden then hidden = true end
                    p = rawget(p, '_fc') and p._fc.parent or nil
                end
            end
            local ok, x, y, w, h, d = pcall(function() return c.Left(), c.Top(), c.Right() - c.Left(), c.Bottom() - c.Top(), c.Depth() end)
            if ok then
                table.insert(list, { c = c, kind = c._fc.kind, name = c._fc.name, x = x, y = y, w = w, h = h, d = d,
                                     hidden = hidden, tex = c._fc.texture, color = c._fc.color, uv = c._fc.uv,
                                     text = c._fc.text, size = c._fc.size, tcolor = c._fc.kind == 'Text' and c._fc.color or nil,
                                     alpha = c._fc.alpha, id = c._fc.id, font = c._fc.font,
                                     items = c._fc.items, top = c._fc.top })
            end
        end
    end
    return list
end

--- A mouse event at screen x, y as the engine would deliver it (as far as known): to the
--- topmost visible control with hit testing that contains the point, then up its parents
--- until one handles it. Returns the control that handled it (or nil) and the first one hit.
-- the topmost control at x, y that takes the mouse (visible, hit test on)
function FA_ControlAt(G, x, y)
    local best, bestD, bestId = nil, nil, nil
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c._fc.hit and not c._fc.hidden then
            local ok, l, t, r, b, d = pcall(function() return c.Left(), c.Top(), c.Right(), c.Bottom(), c.Depth() end)
            if ok and x >= l and x < r and y >= t and y < b then
                if not best or d > bestD or (d == bestD and c._fc.id > bestId) then
                    best, bestD, bestId = c, d, c._fc.id
                end
            end
        end
    end
    return best
end

local function Bubble(c, event)
    while c do
        local handler = c.HandleEvent
        if handler and handler(c, event) then return c end
        c = rawget(c, '_fc') and c._fc.parent or nil
    end
    return nil
end

-- Moho: the control under the mouse is found when the mouse MOVES (MouseExit to the old one,
-- MouseEnter to the new one); the wheel then goes to that control and on to its parents while
-- they answer false, until the mouse moves again. A control hidden since gets nothing.
function FA_MoveMouse(G, x, y)
    local now = FA_ControlAt(G, x, y)
    local old = rawget(G, "FA_HOVER")
    if old ~= now then
        if old and not rawget(old, '_destroyed') and old.HandleEvent then
            old.HandleEvent(old, { Type = 'MouseExit', Modifiers = {}, MouseX = x, MouseY = y })
        end
        if now and now.HandleEvent then
            now.HandleEvent(now, { Type = 'MouseEnter', Modifiers = {}, MouseX = x, MouseY = y })
        end
    end
    rawset(G, "FA_HOVER", now)
    return now
end

function FA_Wheel(G, rotation)
    local c = rawget(G, "FA_HOVER")
    if not c or rawget(c, '_destroyed') or c._fc.hidden then return nil end
    return Bubble(c, { Type = 'WheelRotation', WheelRotation = rotation, Modifiers = {}, KeyCode = 0 })
end

-- The engine's keyboard focus (faf-re CMauiControl.cpp MAUI_SetKeyboardFocus): one control
-- has it; the one that had it is told through OnKeyboardFocusChange ("another control takes
-- keyboard focus", FA's control.lua), also when the focus goes to nobody.
function FA_SetKeyboardFocus(G, control)
    local prev = rawget(G, 'FA_KEYBOARD')
    rawset(G, 'FA_KEYBOARD', control)
    if prev and not rawget(prev, '_destroyed') then
        local fn = prev.OnKeyboardFocusChange
        if type(fn) == 'function' then fn(prev) end
    end
end

function FA_Mouse(G, x, y, etype, rotation)
    local best, bestD, bestId = nil, nil, nil
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c._fc.hit then
            local hidden = c._fc.hidden
            if not hidden then
                local ok, l, t, r, b, d = pcall(function() return c.Left(), c.Top(), c.Right(), c.Bottom(), c.Depth() end)
                if ok and x >= l and x < r and y >= t and y < b then
                    if not best or d > bestD or (d == bestD and c._fc.id > bestId) then
                        best, bestD, bestId = c, d, c._fc.id
                    end
                end
            end
        end
    end
    local event = { Type = etype or 'ButtonPress', Modifiers = { Left = true }, MouseX = x, MouseY = y,
                    x = x, y = y, KeyCode = 0, WheelRotation = rotation or 0 }
    local press = (etype or 'ButtonPress') == 'ButtonPress' or etype == 'ButtonDClick'
    -- a press on another control: the focused one hears OnLoseKeyboardFocus (CMauiEventMapper);
    -- an edit box gives the focus up first, any other control keeps it. A press on an edit box
    -- gives it the focus.
    local focused = rawget(G, 'FA_KEYBOARD')
    if press and focused and focused ~= best and not rawget(focused, '_destroyed') then
        if type(focused.AbandonFocus) == 'function' then focused:AbandonFocus() end
        local fn = focused.OnLoseKeyboardFocus
        if type(fn) == 'function' then fn(focused) end
    end
    if press and best and type(best.AcquireFocus) == 'function' then best:AcquireFocus() end
    local c = best
    while c do
        local handler = c.HandleEvent
        if handler and handler(c, event) then
            if (etype or 'ButtonPress') == 'ButtonPress' then
                local ok, uimain = pcall(G.import, '/lua/ui/uimain.lua')
                if ok and uimain.OnMouseButtonPress then uimain.OnMouseButtonPress(event) end
            end
            return c, best
        end
        c = rawget(c, '_fc') and c._fc.parent or nil
    end
    if (etype or 'ButtonPress') == 'ButtonPress' then
        local ok, uimain = pcall(G.import, '/lua/ui/uimain.lua')
        if ok and uimain.OnMouseButtonPress then uimain.OnMouseButtonPress(event) end
    end
    return nil, best
end
