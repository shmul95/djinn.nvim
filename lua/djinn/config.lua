-- SECURITY: redacted-logging rule — never log request payloads, headers, or anything key-shaped; they may carry API keys. Logs and notifications carry status and sanitized error messages only.
-- No option or field ever holds a secret VALUE: api_key_env holds the NAME of an environment variable; api_key_file holds a PATH to a runtime secret file.

local M = {}

M.defaults = {
  model           = "claude-haiku-4-5",
  base_url        = "https://api.anthropic.com",
  keymap          = "<leader>d",
  api_key_env     = "ANTHROPIC_API_KEY",
  -- api_key_file = nil, -- optional PATH to a file holding the key; read at request time, never stored
  curl_bin        = nil,  -- nil => resolve at request time via vim.fn.exepath("curl") (Phase 3); Nix always supplies an absolute pkgs.curl path
  budgets         = {
    context_tokens    = 4000,
    max_output_tokens = 1024,
  },
}

local function deep_copy(value)
  if type(value) ~= "table" then
    return value
  end
  local copy = {}
  for k, v in pairs(value) do
    copy[k] = deep_copy(v)
  end
  return copy
end

-- The known top-level keys are the frozen contract in the plan <interfaces>
-- block (model, base_url, keymap, api_key_env, curl_bin, budgets).
-- Unknown top-level keys are copied through unchanged (forward compatibility
-- for Phases 2-4).
function M.merge(opts)
  if opts ~= nil and type(opts) ~= "table" then
    error("djinn.nvim: setup opts must be a table")
  end
  local merged = deep_copy(M.defaults)
  if opts == nil then
    return merged
  end
  for key, value in pairs(opts) do
    if key ~= "budgets" then
      if value ~= nil then
        merged[key] = deep_copy(value)
      end
    end
  end
  if opts.budgets ~= nil then
    if type(opts.budgets) ~= "table" then
      error("djinn.nvim: budgets.context_tokens and budgets.max_output_tokens must be positive integers")
    end
    for _, field in ipairs({ "context_tokens", "max_output_tokens" }) do
      local x = opts.budgets[field]
      if x ~= nil then
        if type(x) ~= "number" or x <= 0 or math.floor(x) ~= x then
          error("djinn.nvim: budgets.context_tokens and budgets.max_output_tokens must be positive integers")
        end
        merged.budgets[field] = x
      end
    end
    for key, value in pairs(opts.budgets) do
      if key ~= "context_tokens" and key ~= "max_output_tokens" and value ~= nil then
        merged.budgets[key] = deep_copy(value)
      end
    end
  end
  return merged
end

-- config.lua stays free of vim.*: only os.getenv and io.open are used here.
local function trim(text)
  return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Expand ${NAME} and $NAME environment references (and nothing else: no
-- command substitution, no ~). agenix's Home Manager paths are shell-style
-- strings like "${XDG_RUNTIME_DIR}/agenix/<name>". An unset or empty variable
-- is an error, never a silent empty replacement that would open a wrong path.
local function expand_env(text)
  local missing = nil
  local function lookup(name)
    local value = os.getenv(name)
    if value == nil or value == "" then
      missing = missing or name
      return ""
    end
    return value
  end
  local expanded = text:gsub("%${([%a_][%w_]*)}", lookup):gsub("%$([%a_][%w_]*)", lookup)
  if missing then
    return nil, missing
  end
  return expanded, nil
end

-- Resolve the API key at request time. Precedence: a non-empty env var named
-- by config.api_key_env wins; otherwise the file at config.api_key_file.
-- Returns key, nil on success or nil, message on failure. Messages carry the
-- env var NAME and the file PATH only, never key material.
function M.resolve_api_key(config)
  local env_name = config.api_key_env
  local from_env = env_name and os.getenv(env_name) or nil
  if type(from_env) == "string" and from_env ~= "" then
    return from_env, nil
  end
  local raw_path = config.api_key_file
  if type(raw_path) ~= "string" or raw_path == "" then
    return nil, "API key not found in " .. tostring(env_name) .. " (set it, or set api_key_file)"
  end
  local path, missing_var = expand_env(raw_path)
  if not path then
    return nil, "api_key_file references unset variable " .. missing_var .. ": " .. raw_path
  end
  local handle = io.open(path, "r")
  if not handle then
    return nil, "cannot read api_key_file " .. path
  end
  local data = handle:read("*a")
  handle:close()
  if type(data) ~= "string" then
    return nil, "cannot read api_key_file " .. path
  end
  local resolved_key = trim(data)
  if resolved_key == "" then
    return nil, "api_key_file is empty: " .. path
  end
  return resolved_key, nil
end

return M
