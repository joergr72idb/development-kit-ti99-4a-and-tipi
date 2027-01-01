-- Runs inside the kit's MAME (tools/ti.sh). Starts the cartridge from the console's menu; in a shot it then
-- plays the lines of TI_SCRIPT, writes the screen as a picture and as text (TI_TEXT) and ends MAME. With TI_CONTROL
-- (make mcp) it loads that file, the remote control.
local m = manager.machine
local keyfile, textfile = os.getenv("TI_SCRIPT"), os.getenv("TI_TEXT")

local function wait(s)
  local stop = m.time:as_double() + s
  while m.time:as_double() < stop do coroutine.yield() end
end

local function field(name)                       -- "FCTN", "Enter", "e" (its field is "e  E  Cursor Up"), "P1 Up"
  for _, p in pairs(m.ioport.ports) do
    for f, fi in pairs(p.fields) do
      if f == name or (#name == 1 and f:sub(1, 2) == name .. " ") then return fi end
    end
  end
  error("no key " .. name)
end

local function press(names)
  local down = {}
  for n in names:gmatch("[^+]+") do down[#down + 1] = field(n) end
  for _, f in ipairs(down) do f:set_value(1); wait(0.04) end
  wait(0.08)
  for i = #down, 1, -1 do down[i]:clear_value() end
  wait(0.12)
end

-- a character above 127 with the picture of an ordinary one is that one (make new's platform.c shows coloured text
-- like that), any other a picture: '#'
local function lookalike(vram, patterns, c)
  local function picture(n)
    local t = {}
    for i = 0, 7 do t[#t + 1] = vram:read_u8((patterns + n * 8 + i) & 0x3fff) end
    return table.concat(t, ",")
  end
  local p = picture(c)
  for n = 32, 126 do if picture(n) == p then return string.char(n) end end
  return "#"
end

local function screen()
  local vdp = m.devices[":vdp"]
  local vram = vdp.spaces["vram"]
  local function reg(n) return emu.item(vdp.items["0/m_Regs[" .. n .. "]"]):read(0) end
  if reg(0) & 2 ~= 0 then return "(bitmap mode: no text)\n" end
  local cols = reg(1) & 0x10 ~= 0 and 40 or 32
  local base, blanks = (reg(2) & 15) * 0x400, 0
  for i = 0, cols * 24 - 1 do if vram:read_u8(base + i) == 0x80 then blanks = blanks + 1 end end
  local shift = blanks > cols * 12 and 0x60 or 0          -- TI BASIC keeps its characters 96 higher
  local out = {}
  for y = 0, 23 do
    local line = {}
    for x = 0, cols - 1 do
      local c = vram:read_u8(base + y * cols + x) - shift
      line[#line + 1] = (c >= 32 and c < 127) and string.char(c) or
                        (c > 127 and shift == 0) and lookalike(vram, (reg(4) & 7) * 0x800, c) or "."
    end
    out[#out + 1] = (table.concat(line):gsub("%s+$", ""))
  end
  return table.concat(out, "\n") .. "\n"
end

local function main()
  if os.getenv("TI_START") == "1" then
    wait(3); press("Space"); wait(1.5)
    for _ = 1, 5 do                              -- until the menu has taken the key
      press("2"); wait(1.5)                      -- it needs about a second to start the program
      if not screen():find("FOR TI BASIC", 1, true) then break end
    end
  end
  if not keyfile then return end
  for l in io.lines(keyfile) do
    local cmd, arg = l:match("^(%S+) (.*)$")
    if cmd == "wait" then wait(tonumber(arg))
    elseif cmd == "press" then press(arg)
    elseif cmd == "char" then
      m.natkeyboard:post(arg)
      wait(0.25)
    end
  end
  wait(0.3)
  local f = assert(io.open(textfile, "w"))
  f:write(screen())
  f:close()
  m.video:snapshot()
  m:exit()
end

local co = coroutine.create(main)
local control = os.getenv("TI_CONTROL")
if control then
  assert(loadfile(control))({ field = field, screen = screen, started = function() return coroutine.status(co) == "dead" end,
                               restart = function() co = coroutine.create(main) end })
end
emu.register_frame_done(function()
  if coroutine.status(co) == "dead" then return end
  local ok, err = coroutine.resume(co)
  if not ok then print("ti.lua: " .. tostring(err)); if keyfile then m:exit() end end
end)
