-- Medieval factions: register the enabled factions in game (generated).
-- Keys this data does not set are copied from the stock faction each one replaces, so UI
-- mods that add fields to the stock factions find them on ours too.
do
    local MDFactionData = {
        {
            Key = 'kingdom',
            MDStockKey = 'uef',
            Category = 'KINGDOM',
            FactionInUnitBp = 'Kingdom',
            IsCustomFaction = true,
            DisplayName = 'Kingdom',
            SoundPrefix = 'UEF',
            InitialUnit = 'mdl0001',
            CampaignFileDesignator = 'K',
            TransmissionLogColor = 'ffd4a017',
            Icon = '/mods/medievalfaction/textures/ui/common/widgets/faction-icons-alpha_bmp/kingdom_ico.dds',
            VeteranIcon = '/mods/medievalfaction/textures/ui/common/game/veteran-logo_bmp/kingdom-veteran_bmp.dds',
            SmallIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-sm/kingdom_ico.dds',
            LargeIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-lg/kingdom_ico.dds',
            TooltipID = 'lob_uef',
            DefaultSkin = 'kingdom',
            loadingColor = 'FFd4a017',
            IdleEngTextures = {
                T1 = '/mods/medievalfaction/textures/ui/common/icons/units/mdl0105_icon.dds',
                T2 = '/mods/medievalfaction/textures/ui/common/icons/units/mdl0208_icon.dds',
                T2F = '/mods/medievalfaction/textures/ui/common/icons/units/mdl0209_icon.dds',
                T3 = '/mods/medievalfaction/textures/ui/common/icons/units/mdl0309_icon.dds',
                SCU = '/mods/medievalfaction/textures/ui/common/icons/units/mdl0301_icon.dds',
            },
            IdleFactoryTextures = {
                LAND = { '/mods/medievalfaction/textures/ui/common/icons/units/mdb0101_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mdb0201_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mdb0301_icon.dds' },
                AIR = { '/mods/medievalfaction/textures/ui/common/icons/units/mdb0102_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mdb0202_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mdb0302_icon.dds' },
                NAVAL = { '/mods/medievalfaction/textures/ui/common/icons/units/mdb0103_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mdb0203_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mdb0303_icon.dds' },
            },
            GAZ_UI_Info = { BuildingIdPrefixes = { 'mdb', 'zdb' } },
        },
        {
            Key = 'elves',
            MDStockKey = 'aeon',
            Category = 'ELVES',
            FactionInUnitBp = 'Elves',
            IsCustomFaction = true,
            DisplayName = 'Elves',
            SoundPrefix = 'Aeon',
            InitialUnit = 'mvl0001',
            CampaignFileDesignator = 'L',
            TransmissionLogColor = 'ff9fe0a0',
            Icon = '/mods/medievalfaction/textures/ui/common/widgets/faction-icons-alpha_bmp/elves_ico.dds',
            VeteranIcon = '/mods/medievalfaction/textures/ui/common/game/veteran-logo_bmp/elves-veteran_bmp.dds',
            SmallIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-sm/elves_ico.dds',
            LargeIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-lg/elves_ico.dds',
            TooltipID = 'lob_aeon',
            DefaultSkin = 'elves',
            loadingColor = 'FFa8e8b0',
            IdleEngTextures = {
                T1 = '/mods/medievalfaction/textures/ui/common/icons/units/mvl0105_icon.dds',
                T2 = '/mods/medievalfaction/textures/ui/common/icons/units/mvl0208_icon.dds',
                T3 = '/mods/medievalfaction/textures/ui/common/icons/units/mvl0309_icon.dds',
                SCU = '/mods/medievalfaction/textures/ui/common/icons/units/mvl0301_icon.dds',
            },
            IdleFactoryTextures = {
                LAND = { '/mods/medievalfaction/textures/ui/common/icons/units/mvb0101_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mvb0201_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mvb0301_icon.dds' },
                AIR = { '/mods/medievalfaction/textures/ui/common/icons/units/mvb0102_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mvb0202_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mvb0302_icon.dds' },
                NAVAL = { '/mods/medievalfaction/textures/ui/common/icons/units/mvb0103_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mvb0203_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mvb0303_icon.dds' },
            },
            GAZ_UI_Info = { BuildingIdPrefixes = { 'mvb', 'zvb' } },
        },
        {
            Key = 'dwarves',
            MDStockKey = 'cybran',
            Category = 'DWARVES',
            FactionInUnitBp = 'Dwarves',
            IsCustomFaction = true,
            DisplayName = 'Dwarves',
            SoundPrefix = 'Cybran',
            InitialUnit = 'mwl0001',
            CampaignFileDesignator = 'D',
            TransmissionLogColor = 'ffe08a4a',
            Icon = '/mods/medievalfaction/textures/ui/common/widgets/faction-icons-alpha_bmp/dwarves_ico.dds',
            VeteranIcon = '/mods/medievalfaction/textures/ui/common/game/veteran-logo_bmp/dwarves-veteran_bmp.dds',
            SmallIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-sm/dwarves_ico.dds',
            LargeIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-lg/dwarves_ico.dds',
            TooltipID = 'lob_cybran',
            DefaultSkin = 'dwarves',
            loadingColor = 'FFe08a4a',
            IdleEngTextures = {
                T1 = '/mods/medievalfaction/textures/ui/common/icons/units/mwl0105_icon.dds',
                T2 = '/mods/medievalfaction/textures/ui/common/icons/units/mwl0208_icon.dds',
                T3 = '/mods/medievalfaction/textures/ui/common/icons/units/mwl0309_icon.dds',
                SCU = '/mods/medievalfaction/textures/ui/common/icons/units/mwl0301_icon.dds',
            },
            IdleFactoryTextures = {
                LAND = { '/mods/medievalfaction/textures/ui/common/icons/units/mwb0101_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mwb0201_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mwb0301_icon.dds' },
                AIR = { '/mods/medievalfaction/textures/ui/common/icons/units/mwb0102_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mwb0202_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mwb0302_icon.dds' },
                NAVAL = { '/mods/medievalfaction/textures/ui/common/icons/units/mwb0103_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mwb0203_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mwb0303_icon.dds' },
            },
            GAZ_UI_Info = { BuildingIdPrefixes = { 'mwb', 'zwb' } },
        },
        {
            Key = 'djinn',
            MDStockKey = 'seraphim',
            Category = 'DJINN',
            FactionInUnitBp = 'Djinn',
            IsCustomFaction = true,
            DisplayName = 'Undead',
            SoundPrefix = 'Seraphim',
            InitialUnit = 'mjl0001',
            CampaignFileDesignator = 'J',
            TransmissionLogColor = 'ffc9a6ff',
            Icon = '/mods/medievalfaction/textures/ui/common/widgets/faction-icons-alpha_bmp/djinn_ico.dds',
            VeteranIcon = '/mods/medievalfaction/textures/ui/common/game/veteran-logo_bmp/djinn-veteran_bmp.dds',
            SmallIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-sm/djinn_ico.dds',
            LargeIcon = '/mods/medievalfaction/textures/ui/common/faction_icon-lg/djinn_ico.dds',
            TooltipID = 'lob_seraphim',
            DefaultSkin = 'djinn',
            loadingColor = 'FFc9a6ff',
            IdleEngTextures = {
                T1 = '/mods/medievalfaction/textures/ui/common/icons/units/mjl0105_icon.dds',
                T2 = '/mods/medievalfaction/textures/ui/common/icons/units/mjl0208_icon.dds',
                T3 = '/mods/medievalfaction/textures/ui/common/icons/units/mjl0309_icon.dds',
                SCU = '/mods/medievalfaction/textures/ui/common/icons/units/mjl0301_icon.dds',
            },
            IdleFactoryTextures = {
                LAND = { '/mods/medievalfaction/textures/ui/common/icons/units/mjb0101_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mjb0201_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mjb0301_icon.dds' },
                AIR = { '/mods/medievalfaction/textures/ui/common/icons/units/mjb0102_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mjb0202_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mjb0302_icon.dds' },
                NAVAL = { '/mods/medievalfaction/textures/ui/common/icons/units/mjb0103_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mjb0203_icon.dds', '/mods/medievalfaction/textures/ui/common/icons/units/mjb0303_icon.dds' },
            },
            GAZ_UI_Info = { BuildingIdPrefixes = { 'mjb', 'zjb' } },
        },
    }

    local function MDFill(entry, list)
        for _, f in list do
            if f.Key == entry.MDStockKey then
                for k, v in f do
                    if entry[k] == nil then entry[k] = v end
                end
            end
        end
    end

    local function MDAdd(list)
        for _, data in MDFactionData do
            local present = false
            for _, f in list do
                if f.Key == data.Key then present = true end
            end
            if not present then
                local entry = table.copy(data)
                MDFill(entry, list)
                table.insert(list, entry)
            end
        end
    end

    -- later GetFactions() calls (brain components, UI) must see the factions too
    local MDOldGetFactions = GetFactions
    function GetFactions(AllowedMods)
        local list = MDOldGetFactions(AllowedMods)
        MDAdd(list)
        return list
    end

    -- the module already built Factions before this hook ran
    MDAdd(Factions)
    for index, value in Factions do
        FactionIndexMap[value.Key] = index
        FactionDesToKey[value.CampaignFileDesignator] = value.Key
        FactionInUnitBpToKey[value.FactionInUnitBp] = index
    end
end
