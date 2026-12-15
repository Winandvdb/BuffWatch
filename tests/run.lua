-- Buff Sentinel's tests. From the addon folder:  luajit tests/run.lua
-- (optionally a word: only the tests whose name contains it)
-- Exit code 0 when everything passes.
local root = ((arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+$") or ".") .. "/"
package.path = root .. "tests/?.lua;" .. package.path

local W = require("wow")
W.root = root
local only = arg and arg[1]

local allOk = require("check").run(root, W.tocFiles())

local SUITES = { "test_core", "test_features", "test_weapons", "test_profcd", "test_reals", "test_options", "test_review" }
local pass, fail, known = 0, 0, 0
for _, suite in ipairs(SUITES) do
    for _, t in ipairs(require(suite)) do
        if not only or t.name:find(only, 1, true) then
            W.clients = {}
            local ok, err = xpcall(function() t.fn(W) end, debug.traceback)
            -- an error the addon caught and printed (its pcall-wrapped updates) fails the test too
            if ok then
                for _, C in ipairs(W.clients) do
                    for _, line in ipairs(C.chat) do
                        if line:lower():find("error", 1, true) then
                            ok, err = false, "the addon printed: " .. line
                            break
                        end
                    end
                end
            end
            if t.knownBug then
                -- (expected to fail until the bug is fixed; passing means: take the mark off)
                if ok then
                    fail = fail + 1
                    print("FIXED " .. suite .. ": " .. t.name .. " - passes now: remove its knownBug mark")
                else
                    known = known + 1
                    print("bug  " .. suite .. ": " .. t.name .. " (known, still failing)\n     "
                        .. tostring(err):match("^[^\n]*"))
                end
            elseif ok then
                pass = pass + 1
                print("ok   " .. suite .. ": " .. t.name)
            else
                fail = fail + 1
                print("FAIL " .. suite .. ": " .. t.name .. "\n     " .. tostring(err):gsub("\n", "\n     "))
            end
        end
    end
end
print(string.format("\n%d passed, %d failed%s%s", pass, fail,
    known > 0 and string.format(", %d known bug%s", known, known == 1 and "" or "s") or "",
    allOk and "" or ", static check failed"))
os.exit((fail == 0 and allOk) and 0 or 1)
