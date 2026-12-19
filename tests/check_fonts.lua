-- Every font file a look names is in Media\Fonts, with a license beside it.
-- Run from the addon folder: lua tests/check_fonts.lua
local src = assert(io.open("Noir.lua")):read("*a")
local files, count = {}, 0
for file in src:gmatch('"([%w%-]+%.ttf)"') do
    if not files[file] then files[file] = true; count = count + 1 end
end
assert(count >= 16, "font names found: " .. count)
for file in pairs(files) do
    local f = io.open("Media/Fonts/" .. file, "rb")
    assert(f, "missing font " .. file)
    f:close()
    local family = file:match("^(%a+)")
    family = ({ BarlowCondensed = "Barlow" })[family] or family
    local license = io.open("Media/Fonts/OFL-" .. family .. ".txt")
    assert(license, "missing license for " .. file)
    license:close()
end
print(("fonts ok (%d files)"):format(count))
