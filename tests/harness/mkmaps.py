# Test maps for the map window and the map options: /tmp/nltest-maps/maps
import os, shutil, sys
H = os.path.dirname(os.path.abspath(__file__))
OUT = '/tmp/nltest-maps/maps'
SRC = os.path.join(H, 'fixtures', 'scmp_009')
os.makedirs(os.path.join(OUT, 'scmp_009'), exist_ok=True)
for f in os.listdir(SRC):
    shutil.copy(os.path.join(SRC, f), os.path.join(OUT, 'scmp_009', f))
scmap = os.path.join(OUT, 'scmp_009', 'scmp_009.scmap')
if not os.path.exists(scmap):
    open(scmap, 'wb').write(b'\0' * 16)
for d in os.listdir(OUT):
    if d != 'scmp_009':
        shutil.rmtree(os.path.join(OUT, d))

def scenario(folder, name, version, size, armies, typ='skirmish', extra='', desc=None):
    path = os.path.join(OUT, folder)
    os.makedirs(path, exist_ok=True)
    base = folder.split('.')[0]
    names = ','.join("'ARMY_%d'" % (i + 1) for i in range(armies))
    ver = 'map_version = %d,' % version if version else ''
    text = '''version = 3
ScenarioInfo = {
    name = "%s",
    description = "%s",
    type = '%s',
    starts = true,
    preview = '',
    size = {%d, %d},
    %s
    map = '/maps/%s/%s.scmap',
    save = '/maps/scmp_009/scmp_009_save.lua',
    script = '/maps/%s/%s_script.lua',
    Configurations = {
        ['standard'] = {
            teams = {
                { name = 'FFA', armies = {%s} },
            },
        },
    }}
''' % (name, desc or ('A test map: %s.' % name), typ, size, size, ver, folder, base, folder, base, names)
    open(os.path.join(path, base + '_scenario.lua'), 'w').write(text)
    open(os.path.join(path, base + '.scmap'), 'wb').write(b'\0' * 16)
    if extra:
        open(os.path.join(path, base + '_options.lua'), 'w').write(extra)

OPTIONS = '''options = {
    {
        default = 2,
        label = "Spawn Mex",
        help = "Which mass points to spawn.",
        key = 'spawn_mex',
        pref = 'spawn_mex',
        values = {
            { text = "Core only", help = "Only the core mass points.", key = 1 },
            { text = "Standard", help = "The usual mass points.", key = 2 },
            { text = "All", help = "Every mass point.", key = 3 },
        },
    },
    {
        default = 1,
        label = "Crazyrush",
        help = "Mass points that respawn.",
        key = 'crazyrush',
        pref = 'crazyrush',
        values = {
            { text = "Off", help = "No.", key = 'off' },
            { text = "On", help = "Yes.", key = 'on' },
        },
    },
    {
        default = 3,
        label = "Expansion Reclaim",
        help = "Reclaim on the expansions.",
        key = 'exp_reclaim',
        pref = 'exp_reclaim',
        values = { '0', '50', '100', '200' },
        value_text = "%s percent",
        value_help = "Reclaim value.",
    },
}
'''
scenario('adaptive_test.v0002', 'Adaptive Test', 2, 512, 4, extra=OPTIONS)
scenario('adaptive_test.v0001', 'Adaptive Test', 1, 512, 4, extra=OPTIONS)
scenario('tiny_duel', 'Tiny Duel', 1, 256, 2)
scenario('big_sixteen', 'Big Sixteen', 3, 2048, 16)
scenario('a_campaign', 'A Campaign', 1, 1024, 2, typ='campaign')
# map generator maps: made at 20 km, played on a smaller area (the description says how big)
for code, real in (('aaa111', 896), ('bbb222', 832), ('ccc333', 768)):
    scenario('neroxis_map_generator_1.22.2_' + code, 'neroxis_map_generator_1.22.2_' + code, 1, 1024, 2,
             desc='Seed: 1234\\nSpawns: 2\\nMap Size: %d\\nNum Teams: 2\\nTerrain Symmetry: POINT2' % real)
for i in range(1, 41):
    scenario('filler_%02d' % i, 'Filler %02d' % i, 1, [256, 512, 1024, 2048][i % 4], [2, 4, 6, 8, 10, 12][i % 6])
# a broken one: FAF's loader skips it
os.makedirs(os.path.join(OUT, 'broken_map'), exist_ok=True)
open(os.path.join(OUT, 'broken_map', 'broken_map_scenario.lua'), 'w').write('ScenarioInfo = { name = "Broken"\n Config = 1 }\n')
print('maps ready')
