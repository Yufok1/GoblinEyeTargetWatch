-- No color code missing its c: WoW colors text with |cffRRGGBB and prints a
-- code like |ff9eed93 as plain text. Run from the addon folder:
-- lua tests/check_color_codes.lua
local files = {}
for line in assert(io.open("GoblinEyeTargetWatch.toc")):lines() do
    local file = line:match("^([%w_\\/]+%.lua)%s*$")
    if file then files[#files + 1] = file:gsub("\\", "/") end
end
assert(#files >= 10, "files in the toc: " .. #files)
local bad = {}
for _, file in ipairs(files) do
    local n = 0
    for line in assert(io.open(file)):lines() do
        n = n + 1
        local code = line:gsub("||", "")
        -- A pipe, then eight hex digits not starting with c: a color without its c.
        local hit = code:match("|[0-9abdefABDEF]%x%x%x%x%x%x%x")
        if hit then bad[#bad + 1] = ("%s:%d: %s"):format(file, n, hit) end
    end
end
assert(#bad == 0, "color codes missing their c:\n" .. table.concat(bad, "\n"))
print(("color codes ok (%d files)"):format(#files))
