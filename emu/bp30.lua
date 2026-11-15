-- libsnd's voices a vertical blank at a time, from inside its own tick: the
-- chip's envelopes, which tools/spu.py's is held to (tools/spu.py --emu).
--
--   python3 tools/playlog.py replay --script bp30.lua --key K --until F
--                                       over a recorded session, no window
--   ./emu/run.sh debug bp30.lua         or live
--
-- VB     at 0x8006c7d4, in sub_8006c720 (snd_tick's first call, every
--        vertical blank) just after it has copied every voice's ENVX into the
--        voice table's +6: the blank count (0x801c12e8), the 24 envelopes as
--        the chip has them now, the key-on and key-off masks still to go out
--        (0x8009f0f0/f8, 0x801e82f8/8300) -- the voices keyed since the last
--        blank -- and for each of those its registers as they will go
--        (0x8009e844 + 16 v: the volumes, the pitch, the address, the ADSR)
--
-- A voice keyed on in blank t starts when this tick writes the key-on, after
-- its ENVX was read; blank t + 1's ENVX is then its envelope one blank in.
-- Never `return false` from a callback: PCSX-Redux reads that as "remove this
-- breakpoint".

local HERE = debug and debug.getinfo(1, 'S').source:match('^@(.*)[/\\][^/\\]*$') or '.'
local OUT = os.getenv('KF_BP30') or (HERE .. '/../out/lua_bp30.log')
local out = io.open(OUT, 'w')
out:setvbuf('line')
local lines = 0
local function log(s)
    if lines > 2000000 then return end
    lines = lines + 1
    out:write(tostring(s) .. '\n')
end

PCSX.settings.emulator.Debug.Debug = true

local mem = PCSX.getMemPtr()
local function u8(a) return mem[a % 0x200000] end
local function u16(a)
    local b = a % 0x200000
    return mem[b] + mem[b + 1] * 256
end
local function u32(a)
    return u16(a) + u16(a + 2) * 65536
end
local function hex(a, n)
    local t = {}
    for i = 0, n - 1 do t[#t + 1] = string.format('%02x', u8(a + i)) end
    return table.concat(t)
end

local VBLANKS = 0x801c12e8
local VOICE, STRIDE = 0x8009e9dc, 52
local REGS = 0x8009e844

bp30 = PCSX.addBreakpoint(0x8006c7d4, 'Exec', 4, 'bp30 voices', function()
    local env = {}
    for v = 0, 23 do env[#env + 1] = string.format('%x', u16(VOICE + STRIDE * v + 6)) end
    local kon = u16(0x8009f0f0) + u16(0x8009f0f8) * 65536
    local koff = u16(0x801e82f8) + u16(0x801e8300) * 65536
    local keyed = {}
    for v = 0, 23 do
        if kon % (2 ^ (v + 1)) >= 2 ^ v then
            keyed[#keyed + 1] = string.format('%d:%s', v, hex(REGS + 16 * v, 12))
        end
    end
    log(string.format('VB %d env=%s kon=%x koff=%x %s', u32(VBLANKS), table.concat(env, ','),
        kon, koff, table.concat(keyed, ' ')))
end)

if os.getenv('KF_RUN') then
    dofile(HERE .. '/replay.lua')
    out:flush()
else
    log('=== bp30 armed: play, every sound is logged ===')
end
