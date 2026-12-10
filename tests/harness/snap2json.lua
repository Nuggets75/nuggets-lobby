-- lua5.1 snap2json.lua in.lua > out.json
local t = dofile(arg[1])
local function enc(v)
    local ty = type(v)
    if ty == 'nil' then return 'null' end
    if ty == 'number' then return tostring(v) end
    if ty == 'boolean' then return tostring(v) end
    if ty == 'string' then
        return '"' .. string.gsub(v, '[%c"\\]', function(c) return string.format('\\u%04x', string.byte(c)) end) .. '"'
    end
    local parts = {}
    if v[1] ~= nil or next(v) == nil then
        for i = 1, table.getn(v) do parts[i] = enc(v[i]) end
        return '[' .. table.concat(parts, ',') .. ']'
    end
    for k, x in pairs(v) do table.insert(parts, enc(tostring(k)) .. ':' .. enc(x)) end
    return '{' .. table.concat(parts, ',') .. '}'
end
io.write(enc(t))
