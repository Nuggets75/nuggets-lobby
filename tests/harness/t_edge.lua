-- Edge cases: two installed copies, a second lobby window in the same session, the keyboard
-- lent to Snake, leaving the lobby.
dofile(FA_HARNESS .. '/tlib.lua')

print('== two copies installed (v1 and an older v0 under another uid), both load orders')
local all = {}
do
    local P = FA_NewClient('probe', Mounts('two'))
    for uid in pairs(P.import('/lua/mods.lua').AllMods()) do table.insert(all, uid) end
end
local function OrderWith(first)
    local order = { first }
    for _, uid in ipairs(all) do if uid ~= first then table.insert(order, uid) end end
    return order
end
for _, first in ipairs({ 'nuggets-lobby-v0', 'nuggets-lobby-v8' }) do
    for _, ticked in ipairs({ 'nuggets-lobby-v0', 'nuggets-lobby-v8' }) do
        local label = first .. ' loads first, ' .. ticked .. ' ticked'
        local P = NewPlayer('T' .. first .. ticked, 'two', { order = OrderWith(first), selected = { [ticked] = true } })
        local code = ModCode(P)
        Check(code and rawget(code, 'OLDCOPY') == nil, label .. ': the newest copy\'s code runs')
        local R = rawget(P.G, 'NuggetsLobbyMod')
        Check(R.copies['nuggets-lobby-v0'] and R.copies['nuggets-lobby-v8'], label .. ': both copies registered')
        OpenLobby(P)
        local S = code.State()
        local want = '/mods/nuggetslobby/games/'
        if ticked == 'nuggets-lobby-v0' then want = '/mods/nuggetslobbyold/games/' end
        Check(S.on and S.root == want, label .. ': games from the ticked copy (' .. tostring(S.root) .. ')')
        local h = Handlers(P)
        Check(h.NuggetsLobbyHello ~= nil, label .. ': handlers added once')
        local buttons = 0
        for _, b in ipairs(P.buttons or {}) do if b.label == 'Minigames' then buttons = buttons + 1 end end
        Check(buttons == 1, label .. ': one Minigames button')
    end
end

print('== a second lobby window in the same session')
local A = NewPlayer('Alice', 'mod')
local B = NewPlayer('Bob', 'mod')
OpenLobby(A) OpenLobby(B)
ConnectAll()
FA_RUN(7)
local foundBob = false
for _, p in ipairs(A.lobby.NuggetsLobby_LiarsDicePeers()) do if p.name == 'Bob' then foundBob = true end end
Check(foundBob, 'Alice found Bob')
local oldGui = A.gui
oldGui._destroyed = true
-- Alice leaves and joins another lobby: new GUI, new lobbyComm, the same lobby.lua module
NET.byId[A.id] = nil
A.id = 'peer-Alice-2'
NET.byId[A.id] = A
A.connected = {}
B.connected[A.id] = nil
OpenLobby(A)
Check(A.gui ~= oldGui and MinigamesButton(A) ~= nil, 'the new lobby window gets a Minigames button')
Check(table.getn(A.lobby.NuggetsLobby_LiarsDicePeers()) == 0, 'no peers carried over from the last lobby')
ConnectAll()
FA_RUN(7)
local found = false
for _, p in ipairs(A.lobby.NuggetsLobby_LiarsDicePeers()) do if p.name == 'Bob' then found = true end end
Check(found, 'Alice finds Bob again in the new lobby')

print('== the keyboard, lent to Snake')
local chat = A.gui.chatEdit
local lose = function(self) self.took = true end
chat.OnLoseKeyboardFocus = lose
local board = FakeControl('snake')
-- a game's board is a Group: no text box methods
board.AcquireFocus, board.AbandonFocus = nil, nil
Check(A.lobby.NuggetsLobby_BorrowKeyboard(board) == true, 'Snake borrows the keyboard')
Check(board.keyboard == true and chat.OnLoseKeyboardFocus ~= lose, 'the board has it, the chat box does not take it back')
A.lobby.NuggetsLobby_ReturnKeyboard(board)
Check(board.keyboard == false and chat.OnLoseKeyboardFocus == lose and chat.focus == true, 'given back: the chat box has it again')
-- returned as lost (a click into the chat box took it): the take-back comes back, the focus
-- stays where it went
A.lobby.NuggetsLobby_BorrowKeyboard(board)
chat.focus = false
board.keyboard = true
A.lobby.NuggetsLobby_ReturnKeyboard(board, true)
Check(chat.OnLoseKeyboardFocus == lose and chat.focus == false and board.keyboard == true, 'returned as lost: the chat box takes it back again, nothing moves the focus')
A.lobby.NuggetsLobby_BorrowKeyboard(board)
-- the mod switched off while Snake runs gives it back
A.G.SetPreference('active_mods', {})
A.lobby.OnModsChanged({}, {}, true)
Check(chat.OnLoseKeyboardFocus == lose and board.keyboard == false, 'switching the mod off gives the keyboard back')

print('== leaving the lobby / launching (GUI set to false)')
A.G.SetPreference('active_mods', { ['nuggets-lobby-v8'] = true })
A.lobby.OnModsChanged({}, { ['nuggets-lobby-v8'] = true }, true)
local svcRoot = '/mods/nuggetslobby/games/'
local Ta = A.G.import(svcRoot .. 'liarsdice/table.lua')
Check(Ta.Get() ~= nil, "Liar's Dice runs in the lobby")
SetLobbyLocal(A.lobby, 'GUI', false)
Check(Ta.Get() == nil, "no Liar's Dice once the lobby is gone")
FA_RUN(5)
Check(Count(FA_THREAD_ERRORS) == 0, 'no thread errors')
for _, P in ipairs(NET.players) do
    Check(P.errors == 0 and Count(Warnings(P, '[NuggetsLobby]')) == 0, P.name .. ': no errors or warnings')
    for _, l in ipairs(Warnings(P, '[NuggetsLobby]')) do print('    ' .. string.sub(l, 1, 300)) end
end
Done()
