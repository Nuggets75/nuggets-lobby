-- Medieval factions: UI skins (the stock counterpart's textures, our text colour).
do
    skins.kingdom = {
        default = 'uef',
        fontColor = 'ffd4a017',
    }
    skins.elves = {
        default = 'aeon',
        fontColor = 'ff9fe0a0',
    }
    skins.dwarves = {
        default = 'cybran',
        fontColor = 'ffe08a4a',
    }
    skins.djinn = {
        default = 'seraphim',
        fontColor = 'ffc9a6ff',
    }
    for _, key in { 'kingdom', 'elves', 'dwarves', 'djinn' } do
        local skin = skins[key]
        local parent = skins[skin.default]
        while parent do
            table.assimilate(skin, parent)
            parent = skins[parent.default]
        end
    end
end
