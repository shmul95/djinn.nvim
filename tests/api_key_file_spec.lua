local this = debug.getinfo(1, "S").source:sub(2)
local root = this:match("^(.*)/tests/") or "."
package.path = root .. "/lua/?.lua;" .. package.path

local config_mod = require("djinn.config")

local cases = {}
local REQUIRED = {
  "file_read_and_trim",
  "env_wins_over_file",
  "empty_env_falls_through_to_file",
  "unreadable_file_errors",
  "directory_path_errors",
  "empty_file_errors",
  "neither_set_errors",
  "null_and_empty_path_are_unset",
  "error_never_contains_key",
  "env_references_in_path_are_expanded",
  "call_sites_use_resolver",
  "generate_uses_file_key_end_to_end",
}
local function case(name, fn)
  cases[#cases + 1] = { name = name, fn = fn }
end

local ENV = "TEST_KEYFILE_ENV"

local function write_tmp(content)
  local path = vim.fn.tempname()
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
  return path
end

local function resolve(path)
  return config_mod.resolve_api_key({ api_key_env = ENV, api_key_file = path })
end

local function reset()
  vim.env.TEST_KEYFILE_ENV = nil
  vim.env.TEST_KEYFILE_DIR = nil
  vim.env.TEST_KEYFILE_UNSET_VAR = nil
end

case("file_read_and_trim", function()
  reset()
  local path = write_tmp("sk-spec-FILEKEY\n")
  local got, err = resolve(path)
  assert(got == "sk-spec-FILEKEY", "want trimmed key, got " .. tostring(got))
  assert(err == nil, "err want nil")
  os.remove(path)
  local path2 = write_tmp("  sk-spec-FILEKEY \r\n\n")
  local got2, err2 = resolve(path2)
  assert(got2 == "sk-spec-FILEKEY", "want trimmed key (ws), got " .. tostring(got2))
  assert(err2 == nil, "err2 want nil")
  os.remove(path2)
end)

case("env_wins_over_file", function()
  reset()
  local path = write_tmp("sk-spec-FILEKEY\n")
  vim.env.TEST_KEYFILE_ENV = "sk-spec-ENVKEY"
  local got = resolve(path)
  assert(got == "sk-spec-ENVKEY", "env must win, got " .. tostring(got))
  reset()
  os.remove(path)
end)

case("empty_env_falls_through_to_file", function()
  reset()
  local path = write_tmp("sk-spec-FILEKEY\n")
  vim.env.TEST_KEYFILE_ENV = ""
  local got = resolve(path)
  assert(got == "sk-spec-FILEKEY", "empty env must fall through, got " .. tostring(got))
  reset()
  os.remove(path)
end)

case("unreadable_file_errors", function()
  reset()
  local missing = vim.fn.tempname() .. "-missing"
  local got, err = resolve(missing)
  assert(got == nil, "key must be nil")
  assert(type(err) == "string" and err:find("cannot read api_key_file", 1, true), "bad err: " .. tostring(err))
  assert(err:find(missing, 1, true), "err must contain the path")
  assert(not err:find("sk-", 1, true), "err must not contain sk-")
end)

case("directory_path_errors", function()
  reset()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir)
  local got, err = resolve(dir)
  assert(got == nil, "key must be nil")
  assert(type(err) == "string" and err:find("cannot read api_key_file", 1, true), "bad err: " .. tostring(err))
  vim.fn.delete(dir, "rf")
end)

case("empty_file_errors", function()
  reset()
  local path = write_tmp("  \n")
  local got, err = resolve(path)
  assert(got == nil, "key must be nil")
  assert(type(err) == "string" and err:find("api_key_file is empty", 1, true), "bad err: " .. tostring(err))
  os.remove(path)
end)

local NEITHER = "API key not found in TEST_KEYFILE_ENV (set it, or set api_key_file)"

case("neither_set_errors", function()
  reset()
  local got, err = resolve(nil)
  assert(got == nil, "key must be nil")
  assert(err == NEITHER, "bad err: " .. tostring(err))
end)

case("null_and_empty_path_are_unset", function()
  reset()
  local got, err = resolve(vim.NIL)
  assert(got == nil and err == NEITHER, "vim.NIL must be unset, got err " .. tostring(err))
  local got2, err2 = resolve("")
  assert(got2 == nil and err2 == NEITHER, "empty path must be unset, got err " .. tostring(err2))
end)

case("error_never_contains_key", function()
  reset()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir)
  local _, err1 = resolve(dir)
  assert(not err1:find("LEAKCHECK", 1, true), "dir err leaks")
  vim.fn.delete(dir, "rf")
  local path = write_tmp("sk-spec-LEAKCHECK\n  ")
  os.remove(path)
  local empty = write_tmp("  \n")
  local _, err2 = resolve(empty)
  assert(not err2:find("LEAKCHECK", 1, true), "empty err leaks")
  os.remove(empty)
  local _, err3 = resolve(nil)
  assert(not err3:find("LEAKCHECK", 1, true), "neither err leaks")
  local dumped = vim.inspect(select(2, config_mod.resolve_api_key({ api_key_env = ENV })))
  assert(not dumped:find("sk-", 1, true), "inspect leaks sk-")
end)

case("env_references_in_path_are_expanded", function()
  reset()
  local path = write_tmp("sk-spec-EXPANDED\n")
  local dir = vim.fs.dirname(path)
  local base = vim.fs.basename(path)
  vim.env.TEST_KEYFILE_DIR = dir
  local braced = "${TEST_KEYFILE_DIR}/" .. base
  local got1, err1 = resolve(braced)
  assert(got1 == "sk-spec-EXPANDED", "braced form failed: " .. tostring(err1))
  local bare = "$TEST_KEYFILE_DIR/" .. base
  local got2, err2 = resolve(bare)
  assert(got2 == "sk-spec-EXPANDED", "bare form failed: " .. tostring(err2))
  local got3, err3 = resolve("${TEST_KEYFILE_UNSET_VAR}/x")
  assert(got3 == nil, "unset var must fail")
  assert(err3:find("unset variable TEST_KEYFILE_UNSET_VAR", 1, true), "bad err: " .. tostring(err3))
  assert(not err3:find("sk-", 1, true), "err leaks sk-")
  local subst = "$(echo /tmp)/x"
  local got4, err4 = resolve(subst)
  assert(got4 == nil, "command substitution must not run")
  assert(err4:find("cannot read api_key_file", 1, true), "bad err: " .. tostring(err4))
  assert(err4:find(subst, 1, true), "err must contain literal path: " .. tostring(err4))
  local tilde = "~/x"
  local got5, err5 = resolve(tilde)
  assert(got5 == nil, "tilde must not expand")
  assert(err5:find("~/", 1, true), "err must contain literal ~/: " .. tostring(err5))
  reset()
  os.remove(path)
end)

local function read_all(path)
  local f = assert(io.open(path, "r"))
  local content = f:read("*a")
  f:close()
  return content
end

case("call_sites_use_resolver", function()
  for _, rel in ipairs({ "/lua/djinn/client.lua", "/lua/djinn/ui.lua" }) do
    local text = read_all(root .. rel)
    local msg = rel .. ": must call the shared resolver"
    assert(text:find("resolve_api_key(", 1, true), msg)
    assert(not text:find("vim.env[opts.config.api_key_env]", 1, true), rel .. ": direct env read (opts.config)")
    assert(not text:find("vim.env[config.api_key_env]", 1, true), rel .. ": direct env read (config)")
  end
end)

case("generate_uses_file_key_end_to_end", function()
  reset()
  local client = require("djinn.client")
  local key_path = write_tmp("sk-spec-E2EKEY\n")
  local captured_argv
  local header_text
  local orig = vim.system
  vim.system = function(cmd, _, _)
    captured_argv = cmd
    for i, v in ipairs(cmd) do
      if v == "--header" then
        local header_path = cmd[i + 1]:gsub("^@", "")
        header_text = read_all(header_path)
      end
    end
    return { pid = 1, kill = function() end, wait = function() return 0 end }
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "local x = 1" })
  local ok, res1, res2 = pcall(client.generate, {
    config = {
      model = "spec-model",
      api_key_env = ENV,
      api_key_file = key_path,
      curl_bin = "/bin/curl",
      budgets = { max_output_tokens = 256, context_tokens = 1000 },
    },
    prompt = "test",
    buf = buf,
    row = 0,
    on_lines = function() end,
    on_complete = function() end,
  })
  vim.system = orig
  os.remove(key_path)
  assert(ok, "generate threw: " .. tostring(res1))
  assert(res1 ~= nil, "generate returned nil, err: " .. tostring(res2))
  assert(header_text, "no header file captured")
  assert(header_text:find("x-api-key: sk-spec-E2EKEY\n", 1, true), "header file lacks the file key")
  local joined = table.concat(captured_argv, "\0")
  assert(not joined:find("E2EKEY", 1, true), "key leaked into argv")
end)

-- REQUIRED case enforcement
local registered = {}
for _, c in ipairs(cases) do registered[c.name] = true end
for _, name in ipairs(REQUIRED) do
  if not registered[name] then
    error("api_key_file_spec: required case missing: " .. name)
  end
end

local failures = {}
for _, c in ipairs(cases) do
  local ok, err = pcall(c.fn)
  if ok then
    print("PASS " .. c.name)
  else
    failures[#failures + 1] = c.name .. ": " .. tostring(err)
    print("FAIL " .. c.name .. ": " .. tostring(err))
  end
end
if #failures > 0 then
  error("api_key_file_spec: " .. #failures .. " case(s) failed: " .. table.concat(failures, "; "))
end
print("api_key_file_spec: all " .. #cases .. " cases passed")
