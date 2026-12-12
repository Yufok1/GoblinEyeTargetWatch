-- Checks that every file the TOC lists exists and parses, and that the
-- glyph texture Emanate asks for is there. Run: lua5.1 tests/check_toc.lua
local bad = 0
for line in io.lines("GoblinEyeTargetWatch.toc") do
  if line:match("%.lua%s*$") then
    local path = line:gsub("\\", "/"):gsub("%s+$", "")
    local chunk, err = loadfile(path)
    if not chunk then print("FAIL " .. path .. ": " .. tostring(err)); bad = bad + 1 end
  end
end
local f = io.open("Emanate/media/glyphs.tga", "rb")
if not f then print("FAIL Emanate/media/glyphs.tga missing"); bad = bad + 1 else f:close() end
print(bad == 0 and "toc ok" or (bad .. " problems"))
os.exit(bad == 0 and 0 or 1)
