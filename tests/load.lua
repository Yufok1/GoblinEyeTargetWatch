-- Loads the addon's pure-Lua files the way WoW does: each gets (addonName, ns).
local root = (arg and arg[1]) or "Emanate"
local parent = {}
for _, f in ipairs({ "Glyphs.lua", "Sprites.lua", "Shapes.lua", "Core.lua", "Themes.lua" }) do
  local chunk = assert(loadfile(root .. "/" .. f))
  chunk("Emanate", parent)
end
return parent.Emanate
