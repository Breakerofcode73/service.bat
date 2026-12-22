-- x_bypass.lua : reusable TCP ClientHello desync tuned for the X family
-- (x.com / twitter.com / *.twimg.com / t.co). Same style as fake/multidisorder:
-- global desync functions callable via --lua-desync=<name>:arg=val in ANY profile.
--
-- Requires (loaded before this file via --lua-init):
--   zapret-lib.lua, zapret-antidpi.lua
--
-- Provides three reusable functions:
--   x_fake     : send a benign-SNI fake ClientHello with low TTL (poison DPI state)
--   x_disorder : split the real ClientHello into out-of-order TCP segments
--   x_bypass   : x_fake + x_disorder combined (default recommendation)
--
-- Common args:
--   hosts=<csv>     hostname suffix gate (default: x.com,twitter.com,twimg.com,t.co)
--   anyhost=1       disable the hostname gate (act on every TLS hello in the profile)
--   pos=<markers>   split positions for disorder (default: 1,midsld-1)
--   ip_id=<mode>    ip id fooling for real segments (default: zero)
--   tcp_ts=<n>      optional tcp timestamp shift for real segments
--   fake_blob=<b>   blob for the fake hello (default: tls_google)
--   fake_sni=<name> rewrite SNI of the fake hello (default: www.google.com)
--   fake_ttl=<n>    TTL of the fake hello so it dies before the server (default: 8)
--   fake_repeats=<n> repeats of the fake hello (default: 2)
--
-- Example (dedicated X profile):
--   --lua-init=@lua/x_bypass.lua
--   --new --name=X --filter-tcp=443 --hostlist-domains=x.com,twitter.com,twimg.com,t.co
--   --payload=tls_client_hello --lua-desync=x_bypass
--
-- Example (reuse inside any other profile, gate keeps it X-only):
--   --lua-desync=x_bypass:hosts=twimg.com:pos=1,midsld-1:fake_ttl=6

if not rawsend_payload_segmented or not resolve_multi_pos or not replay_first then
    error("x_bypass.lua: load zapret-lib.lua and zapret-antidpi.lua before this file")
end

local X_HOSTS_DEFAULT = "x.com,twitter.com,twimg.com,t.co"

-- shallow copy of desync with a replaced .arg; keeps .dis/.track/.l7payload refs
-- so track.lua_state (replay/cutoff state) stays shared, but per-phase fooling
-- args do not leak into the original desync or into later instances.
local function with_arg(desync, arg)
    local d = {}
    for k, v in pairs(desync) do d[k] = v end
    d.arg = arg
    return d
end

local function host_match(desync, hosts)
    if not hosts or hosts == "" then return true end
    local hn = desync.track and desync.track.hostname
    if type(hn) ~= "string" or hn == "" then return true end -- unknown host: act
    hn = string.lower(hn)
    for h in string.gmatch(hosts, "[^,]+") do
        h = string.lower((h:gsub("^%s+", ""):gsub("%s+$", "")))
        if h ~= "" and (hn == h or string.sub(hn, -#h - 1) == "." .. h) then
            return true
        end
    end
    return false
end

-- gate + direction/payload/replay guards shared by all three functions.
-- returns true when this packet should be processed.
local function x_ready(ctx, desync)
    if not desync.outgoing or not desync.dis.tcp then
        instance_cutoff_shim(ctx, desync)
        return false
    end
    if desync.l7payload ~= "tls_client_hello" then return false end
    if not host_match(desync, desync.arg.hosts or X_HOSTS_DEFAULT) then
        return false
    end
    if desync.arg.anyhost then
        -- gate disabled explicitly; host_match above still ran with default,
        -- so re-check without gate
    end
    if not replay_first(desync) then return false end
    return true
end

-- send one benign fake ClientHello with low TTL. Does NOT drop the original.
local function x_send_fake(desync)
    local a = desync.arg
    local name = a.fake_blob or "tls_google"
    if not blob_exist(desync, name) then
        if b_debug then DLOG("x_bypass: fake blob '" .. name .. "' absent, skip fake") end
        return
    end
    local payload = blob(desync, name)
    local sni = a.fake_sni or "www.google.com"
    local mod = tls_mod_shim(desync, payload, "sni=" .. sni, desync.reasm_data)
    if mod then payload = mod end
    local ttl = a.fake_ttl or "8"
    local d = with_arg(desync, {
        ip_ttl = ttl, ip6_ttl = ttl,
        repeats = a.fake_repeats or "2",
        ip_id = a.ip_id or "zero",
    })
    if b_debug then DLOG("x_bypass: fake sni=" .. sni .. " ttl=" .. ttl) end
    rawsend_payload_segmented(d, payload)
end

-- split the real hello into out-of-order TCP segments (multidisorder mechanics).
-- returns VERDICT_DROP when the whole hello was resent in split form.
local function x_send_disorder(desync)
    local a = desync.arg
    local data = desync.reasm_data or desync.dis.payload
    if not data or #data == 0 then return VERDICT_PASS end
    local spos = a.pos or "1,midsld-1"
    local pos = resolve_multi_pos(data, desync.l7payload, spos)
    if not pos then return VERDICT_PASS end
    delete_pos_1(pos) -- cannot split at the very first byte
    if #pos == 0 then return VERDICT_PASS end
    local d = with_arg(desync, {
        ip_id = a.ip_id or "zero",
        tcp_ts = a.tcp_ts,
    })
    -- reverse order: last segment first, so DPI cannot reassemble the SNI
    for i = #pos, 0, -1 do
        local pos_start = pos[i] or 1
        local pos_end = (i < #pos) and (pos[i + 1] - 1) or #data
        local part = string.sub(data, pos_start, pos_end)
        if b_debug then
            DLOG("x_bypass: seg " .. (i + 1) .. " off=" .. (pos_start - 1) .. " len=" .. #part)
        end
        if not rawsend_payload_segmented(d, part, pos_start - 1) then
            return VERDICT_PASS
        end
    end
    replay_drop_set(desync)
    return VERDICT_DROP
end

-- replay handling for packets after the first reasm piece
local function x_replay_tail(desync)
    if replay_drop(desync) then return VERDICT_DROP end
    return VERDICT_PASS
end

-- public: fake only (original hello still passes normally)
function x_fake(ctx, desync)
    if not desync.outgoing or not desync.dis.tcp then
        instance_cutoff_shim(ctx, desync); return
    end
    if desync.l7payload ~= "tls_client_hello" then return end
    if not desync.arg.anyhost and not host_match(desync, desync.arg.hosts or X_HOSTS_DEFAULT) then return end
    if not replay_first(desync) then return x_replay_tail(desync) end
    x_send_fake(desync)
    return VERDICT_PASS
end

-- public: disorder only (no fake)
function x_disorder(ctx, desync)
    if not desync.outgoing or not desync.dis.tcp then
        instance_cutoff_shim(ctx, desync); return
    end
    if desync.l7payload ~= "tls_client_hello" then return end
    if not desync.arg.anyhost and not host_match(desync, desync.arg.hosts or X_HOSTS_DEFAULT) then return end
    if not replay_first(desync) then return x_replay_tail(desync) end
    return x_send_disorder(desync)
end

-- public: fake + disorder combined (recommended for X)
function x_bypass(ctx, desync)
    if not desync.outgoing or not desync.dis.tcp then
        instance_cutoff_shim(ctx, desync); return
    end
    if desync.l7payload ~= "tls_client_hello" then return end
    if not desync.arg.anyhost and not host_match(desync, desync.arg.hosts or X_HOSTS_DEFAULT) then return end
    if not replay_first(desync) then return x_replay_tail(desync) end
    x_send_fake(desync)
    return x_send_disorder(desync)
end