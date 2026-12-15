-- Static checks for every file in the TOC, without the game:
--  * it compiles (a syntax error names the file and line);
--  * every global it writes is one it may write (no forgotten `local`);
--  * every global it reads is a known name (catches typos in API names).
-- Reads LuaJIT's bytecode, so it needs LuaJIT (WoW's Lua 5.1 dialect).
local jutil = require("jit.util")
local vmdef = require("jit.vmdef")
local bit = require("bit")

local M = {}

local function opname(ins)
    local o = bit.band(ins, 0xff) * 6
    return (vmdef.bcnames:sub(o + 1, o + 6):gsub("%s+$", ""))
end

-- every GGET / GSET in a function and the functions inside it
local function walk(fn, file, out)
    for pc = 1, 1e9 do
        local ins = jutil.funcbc(fn, pc)
        if not ins then break end
        local op = opname(ins)
        if op == "GGET" or op == "GSET" then
            local name = jutil.funck(fn, -bit.rshift(ins, 16) - 1)
            out[#out + 1] = { op = op, name = name, file = file, line = jutil.funcinfo(fn, pc).currentline }
        end
    end
    for n = -1, -1e9, -1 do
        local k = jutil.funck(fn, n)
        if k == nil then break end
        if type(k) == "proto" then walk(k, file, out) end
    end
end

local function set(list)
    local t = {}
    for _, v in ipairs(list) do t[v] = true end
    return t
end

-- returns true when everything is fine; prints each problem
function M.run(root, files)
    local allowed = dofile(root .. "tests/globals.lua")
    local reads, writes = set(allowed.reads), set(allowed.writes)
    local problems = 0
    for _, file in ipairs(files) do
        local fn, err = loadfile(root .. file)
        if not fn then
            print("FAIL syntax: " .. tostring(err))
            problems = problems + 1
        else
            local uses = {}
            walk(fn, file, uses)
            for _, u in ipairs(uses) do
                if u.op == "GSET" and not writes[u.name] then
                    print(string.format("FAIL %s:%d writes the global %q (missing `local`?)", u.file, u.line, u.name))
                    problems = problems + 1
                elseif u.op == "GGET" and not reads[u.name] then
                    print(string.format("FAIL %s:%d reads an unknown global %q (typo? or add it to tests/globals.lua)",
                        u.file, u.line, u.name))
                    problems = problems + 1
                end
            end
        end
    end
    if problems == 0 then print(string.format("ok   static check: %d files compile, globals known", #files)) end
    return problems == 0
end

return M
