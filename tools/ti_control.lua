-- The remote control of the kit's MAME (make mcp): tools/ti.lua loads it, tools/ti_mcp.py talks to it.
-- Socket: ctl/ti.sock below build/mame, a folder only its owner can enter. One client, one line per command, its words
-- divided by tabs; the answer is one line, "ok<tab>..." or "error<tab>text". Bytes go through files in ctl/.
--
-- The debugger runs with "-debugger none": it lets a stopped machine run on as soon as the Lua functions called at the
-- stop come back. So a stop is held in here: hold() takes the commands and asks the window system for its events until
-- one of them lets the machine go on.
local kit = ...                                  -- from ti.lua: press(names), field(name), screen(), started(), restart()
local m = manager.machine
local cpu = m.devices[":maincpu"]
local debug, console = cpu.debug, m.debugger
local SOCK, AGAIN = "ctl/ti.sock", "ctl/again"
local sock, pending = nil, ""
local holding, held, letgo, reason = false, false, false, ""
local wanted = false                             -- pause: a stop that was asked for
local registers = {}                             -- watched VDP registers: number -> id of the watchpoint
local clock = 0

local function listen()
  if sock then sock:close() end
  os.remove(SOCK); os.remove(AGAIN)
  sock, pending = emu.file("", 7), ""            -- read, write, create: it listens
  local err = sock:open("domain." .. SOCK)
  if err then error("no control socket: " .. tostring(err)) end
end

-- a console command and what it printed (the console keeps only so many lines: a mark tells where this answer begins)
local marks = 0
local function command(text)
  marks = marks + 1
  local mark = "#" .. marks
  console:command('printf "' .. mark .. '"')
  console:command(text)
  local log, out = console.consolelog, {}
  for i = #log, 1, -1 do
    if log[i] == mark then break end
    table.insert(out, 1, log[i])
  end
  return out
end

local function item(dev, name, i) return emu.item(m.devices[dev].items["0/" .. name]):read(i or 0) end

local function state()
  local s = cpu.state
  local out = { string.format("pc=%04X", s.CURPC.value), string.format("wp=%04X", s.WP.value), string.format("st=%04X", s.ST.value) }
  for i = 0, 15 do out[#out + 1] = string.format("r%d=%04X", i, s["R" .. i].value) end
  return table.concat(out, "\t")
end

local function go(how)                           -- how: a function that lets the machine run on
  if not held then error("the TI is running: pause first", 0) end
  command("")                                    -- a mark: the reason of the next stop is behind it
  how(); held = false; letgo = true
end

-- until the next stop, or seconds of the TI's time: true when it stopped
local function run_for(seconds)
  local stop = m.time:as_double() + seconds
  while m.time:as_double() < stop do
    coroutine.yield()
    if held then return true end
  end
  return false
end

local fetch
local function stopped_by(seconds)
  if run_for(seconds) then return "stopped\t" .. state() end
  wanted = true; console.execution_state = "stop"
  while not held do coroutine.yield() end
  return "late\t" .. state()
end

-- The CPU stops with its next instruction already fetched and decoded. After another program counter, or another
-- instruction in the memory there, that would be the old one. MAME cannot decode at will, so the CPU does it: from a
-- saved state some instruction is made to end right before the place; what the CPU has decoded then is taken over
-- into the state as it was. Nothing else remains of it.
local DECODED = { "IR", "MPC", "m_command", "m_byteop", "m_program_index", "m_caller_index", "m_caller_MPC", "m_pass", "m_state", "m_mem_phase",
                  "m_get_destination", "m_regnumber", "m_address", "m_address_saved", "m_address_copy", "m_current_value", "m_register_contents",
                  "m_source_even", "m_destination_even", "m_source_address", "m_source_value", "m_count", "m_value", "m_value_copy" }
function fetch(place)
  local items, before, why, watched = cpu.items, m:buffer_save(), reason, registers
  local function one() go(function() debug:step() end); stopped_by(1); return cpu.state.CURPC.value end
  local found
  registers = {}
  for _ = 1, 60 do
    local here = m:buffer_save()
    local from = (place - 4) & 0xfffe
    cpu.state.PC.value = from
    local length = (one() - from) & 0xffff
    m:buffer_load(here)
    cpu.state.PC.value = (place - length) & 0xfffe
    if one() == place then
      found = {}
      for _, n in ipairs(DECODED) do
        if items["0/" .. n] then found[n] = emu.item(items["0/" .. n]):read(0) end
      end
      break
    end
    m:buffer_load(here)                          -- a jump: the next one
    one()
  end
  m:buffer_load(before)
  registers, reason = watched, why
  if not found then error("the CPU cannot be set there now: step once and try again", 0) end
  for n, v in pairs(found) do emu.item(items["0/" .. n]):write(0, v) end
  cpu.state.PC.value = place
  m:buffer_load(m:buffer_save())                 -- MAME finds its way in the decoded instruction again after a load
end

local function running() if held then error("the TI stands still at a stop: continue first", 0) end end

local C = {}
function C.status()
  return table.concat({ held and "stopped" or "running", held and reason or "", string.format("%.3f", m.time:as_double()),
                        kit.started() and "1" or "0", m.system.name }, "\t")
end
C.regs = state
function C.press(names, seconds)
  running()
  local down = {}
  for n in names:gmatch("[^+]+") do down[#down + 1] = kit.field(n) end
  for _, f in ipairs(down) do f:set_value(1); run_for(0.04) end
  run_for(tonumber(seconds))
  for i = #down, 1, -1 do down[i]:clear_value() end
  run_for(0.12)
  return ""
end
function C.char(code)
  running()
  m.natkeyboard:post(string.char(tonumber(code)))
  run_for(0.25)
  return ""
end
function C.hold(names) for n in names:gmatch("[^+]+") do kit.field(n):set_value(1) end return "" end
function C.release(names) for n in names:gmatch("[^+]+") do kit.field(n):clear_value() end return "" end
function C.run(frames) running(); run_for(tonumber(frames) / 60); return held and "stopped" or "" end
function C.screen()
  local f = assert(io.open("ctl/screen.txt", "w"))
  f:write(kit.screen()); f:close()
  return ""
end
function C.shot() m.screens[":screen"]:snapshot("ctl/shot.png"); return "" end
-- the debugger reads without side effects: a look at the VDP's or the GROMs' ports does not move their addresses
function C.peek(addr, length) command(string.format("save ctl/memory.bin,%s,%s", addr, length)); return "" end
-- whole words: MAME's debugger clears the byte before an odd address when it writes only that one
function C.poke(addr, hex)
  local a, i = tonumber(addr), 0
  for word in hex:gmatch("%x%x%x%x") do
    console:command(string.format("w@%x=%s", a + i, word)); i = i + 2
  end
  local pc = cpu.state.CURPC.value
  if held and pc >= a and pc < a + i then fetch(pc) end
  return ""
end
function C.vpeek(addr, length)
  local vram, t = m.devices[":vdp"].spaces.vram, {}
  for i = 0, tonumber(length) - 1 do t[#t + 1] = string.char(vram:read_u8((tonumber(addr) + i) & 0x3fff)) end
  local f = assert(io.open("ctl/memory.bin", "wb"))
  f:write(table.concat(t)); f:close()
  return ""
end
function C.dasm(addr, length) command(string.format("dasm ctl/dasm.txt,%s,%s", addr, length)); return "" end
function C.set(name, value)
  if not held then error("the TI is running: pause first", 0) end
  if name == "PC" then fetch(tonumber(value)) else cpu.state[name].value = tonumber(value) end
  return state()
end
function C.add(addr, condition) return tostring(debug:bpset(tonumber(addr), condition or "", "")) end
function C.watch(kind, addr, length, condition, register)
  local id = debug:wpset(cpu.spaces.program, kind, tonumber(addr), tonumber(length), condition or "", "")
  if register then registers[id] = true end
  return tostring(id)
end
function C.remove(id) debug:bpclear(tonumber(id)); return "" end
function C.unwatch(id) debug:wpclear(tonumber(id)); registers[tonumber(id)] = nil; return "" end
function C.clear() debug:bpclear(); debug:wpclear(); registers = {}; return "" end
function C.pause()
  if not held then wanted = true; console.execution_state = "stop"; while not held do coroutine.yield() end end
  return state()
end
C["continue"] = function() if held then go(function() debug:go() end) end return "" end
function C.step() go(function() debug:step() end); return stopped_by(5) end
function C.over() go(function() console:command("over") end); return stopped_by(5) end
-- MAME's own "out" misses the return: here it is looked for, B *R11 or RTWP, in this function (calls run as a whole)
function C.out()
  local stop = os.clock() + 4
  while true do
    command(string.format("save ctl/word.bin,%x,2", cpu.state.CURPC.value))
    local f = assert(io.open("ctl/word.bin", "rb"))
    local word = f:read(2); f:close()
    local last = word == "\x04\x5b" or word == "\x03\x80"
    local res = C.over()
    if last or reason ~= "" or res:sub(1, 4) == "late" then return res end
    if os.clock() > stop then return "late\t" .. state() end
  end
end
function C.history(n)
  local out = {}
  for _, l in ipairs(command("history :maincpu," .. n)) do out[#out + 1] = l end
  return table.concat(out, "\t")
end
function C.chips()
  local out = {}
  local function add(name, v) out[#out + 1] = name .. "=" .. v end
  for i = 0, 7 do add("vdp" .. i, item(":vdp", "m_Regs[" .. i .. "]")) end
  add("vdpstatus", item(":vdp", "m_StatusReg")); add("vdpaddr", item(":vdp", "m_Addr")); add("vdplatch", item(":vdp", "m_latch"))
  for i = 0, 7 do add("snd" .. i, item(":soundchip", "m_register", i)) end
  add("intmask", item(":tms9901", "m_int_mask")); add("clock", item(":tms9901", "m_clock_register")); add("counter", item(":tms9901", "m_decrementer_value"))
  return table.concat(out, "\t")
end
function C.freeze()
  local ran = not held
  if ran then C.pause() end
  local data = m:buffer_save()
  if ran then C["continue"]() end
  if not data then error("MAME could not save its state", 0) end
  local f = assert(io.open("ctl/state.bin", "wb"))
  f:write(data); f:close()
  return tostring(#data)
end
function C.restore()
  local f = assert(io.open("ctl/state.bin", "rb"))
  local data = f:read("a"); f:close()
  -- at a stop only: in a running MAME the time would go backwards under its feet
  local ran = not held
  if ran then C.pause() end
  local ok = m:buffer_load(data)
  if ran then C["continue"]() end
  if not ok then error("MAME does not take this state", 0) end
  return ""
end
function C.reset() running(); m:soft_reset(); kit.restart(); return "" end
function C.quit() m:exit(); if held then held = false; letgo = true; debug:go() end return "" end
-- the client goes: nobody is left to let the machine run on
function C.bye() C.clear(); if held then go(function() debug:go() end) end return "bye" end

local function answer(line)
  local words = {}
  for w in (line .. "\t"):gmatch("(.-)\t") do words[#words + 1] = w end
  local f = C[words[1]]
  for i = 2, #words do if words[i] == "" then words[i] = nil end end
  if not f then return "error\tunknown command " .. words[1] end
  local ok, res = pcall(f, table.unpack(words, 2, 6))
  return (ok and "ok\t" or "error\t") .. tostring(res):gsub("\n", " ")
end

local function serve()
  listen()
  while true do
    local data = sock:read(4096)
    if data and #data > 0 then pending = pending .. data; clock = os.clock() end
    local line, rest = pending:match("^(.-)\n(.*)$")
    if line then
      pending = rest
      local reply = answer(line)
      sock:write(reply .. "\n")
      clock = os.clock()
      if reply == "ok\tbye" then listen() end
    else
      coroutine.yield()
    end
  end
end

local server = coroutine.create(serve)
local checks = 0
local function serve_once()
  if coroutine.status(server) == "dead" then return end
  checks = checks + 1
  if checks % 30 == 0 then                       -- a client that was killed cannot say bye: the next one asks like this
    local f = io.open(AGAIN)
    if f then f:close(); listen() end
  end
  local ok, err = coroutine.resume(server)
  if not ok then print("ti_control.lua: " .. tostring(err)) end
end

local function why()
  if wanted then wanted = false; return "" end
  local log = console.consolelog
  local last = log[#log] or ""
  return last:find("^Stopped at") and last or ""
end

local function hold()
  reason = why()
  if next(registers) and reason:find("^Stopped at watchpoint") and registers[tonumber(reason:match("watchpoint (%x+)"))]
     and item(":vdp", "m_latch") ~= 0 then       -- the first of the two bytes: not the register's number yet
    command(""); debug:go(); return
  end
  holding, held, letgo = true, true, false
  local idle = 0
  while not letgo do
    local before = clock
    serve_once()
    if letgo then break end
    if clock ~= before then idle = 0 else idle = idle + 1 end
    if idle > 20 then
      if idle % 8 == 0 then m.video:frame_update() end        -- the window stays alive
      if m.exit_pending then held = false; debug:go(); break end
      local ok, how = os.execute(idle > 200 and "sleep 0.02" or "sleep 0.002")
      if not ok and how == "signal" then m:exit() end         -- Ctrl-C went to the sleep
    end
  end
  holding = false
end

local function tick()
  if holding then return end
  if console.execution_state == "stop" then
    if m.time:as_double() < 0.001 then return end             -- the debugger's stop at the start
    local ok, err = pcall(hold)
    if not ok then holding, held = false, false; print("ti_control.lua: " .. tostring(err)) end
  else
    serve_once()
  end
end
emu.register_periodic(tick)
