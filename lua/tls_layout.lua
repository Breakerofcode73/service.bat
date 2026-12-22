-- tls_layout.lua
-- ============================================================================
--  TL — СТРУКТУРНЫЙ РАЗБОР TLS-РУКОПОЖАТИЯ.
--  Экспортируется ОДНА глобальная таблица TL.
--  Загружать после zapret-lib.lua. desync_util.lua не требуется.
--  Структура ClientHello (смещения 1-based):
--      1        content type = 0x16
--      2..3     версия записи
--      4..5     длина записи
--      6        тип handshake (0x01 = ClientHello)
--      7..9     длина handshake
--      10..11   версия клиента
--      12..43   random
--      44       длина session_id
-- ============================================================================

TL = {}

-- ---------------------------------------------------------------- чтение

local function u8(data, pos)
    return string.byte(data, pos)
end

local function u16(data, pos)
    local a, b = string.byte(data, pos, pos + 1)
    if not a or not b then return nil end
    return a * 256 + b
end

local function u24(data, pos)
    local a, b, c = string.byte(data, pos, pos + 2)
    if not a or not b or not c then return nil end
    return a * 65536 + b * 256 + c
end

-- ---------------------------------------------------------------- разбор

function TL.layout(data)
    if type(data) ~= "string" then return nil end
    local n = #data
    if n < 6 then return nil end
    local b1, b2 = string.byte(data, 1, 2)

    if b1 ~= 0x16 or b2 ~= 0x03 then return nil end

    local L = { n = n }
    L.rec_len = u16(data, 4) or 0
    L.rec_total = 5 + L.rec_len
    L.complete = n >= L.rec_total

    if n < 10 then return L end

    L.hs_type = u8(data, 6)
    L.hs_len = u24(data, 7) or 0
    L.body_start = 10

    if L.hs_type ~= 0x01 then return L end

    local p = 10
    p = p + 2                       -- client_version
    p = p + 32                      -- random
    if p > n then return L end

    local sid_len = u8(data, p)
    if not sid_len then return L end
    p = p + 1 + sid_len

    local cs_len = u16(data, p)
    if not cs_len then return L end
    p = p + 2 + cs_len

    local comp_len = u8(data, p)
    if not comp_len then return L end
    p = p + 1 + comp_len

    local ext_total = u16(data, p)
    if not ext_total then return L end

    L.ext_start = p + 2
    if L.ext_start > n then return L end
    L.ext_end = math.min(n, L.ext_start + ext_total - 1)

    -- Поиск расширения server_name (тип 0x0000).
    local q = L.ext_start
    while q + 3 <= L.ext_end do
        local etype = u16(data, q)
        local elen = u16(data, q + 2)
        if not etype or not elen then break end
        local body = q + 4
        if body + elen - 1 > L.ext_end then break end
        if etype == 0x0000 and elen >= 5 then
            -- server_name: list_len(2) | name_type(1) | name_len(2) | name
            local name_type = u8(data, body + 2)
            local name_len = u16(data, body + 3)
            if name_type == 0x00 and name_len and name_len > 0 then
                local start = body + 5
                if start + name_len - 1 <= L.ext_end then
                    L.sni_name_start = start
                    L.sni_name_len = name_len
                end
            end
            break
        end
        q = body + elen
    end

    return L
end

-- ---------------------------------------------------------------- разрезы

function TL.cuts(data, mode)
    local out, seen = {}, {}
    local n = type(data) == "string" and #data or 0
    if n < 10 then return out end

    local function add(cut)
        if not cut then return end
        cut = math.floor(cut)
        if cut >= 1 and cut <= n - 1 and not seen[cut] then
            seen[cut] = true
            out[#out + 1] = cut
        end
    end

    local L = TL.layout(data)
    if not L then return out end

    if mode == nil or mode == "" then mode = "handshake" end
    mode = tostring(mode)
    mode = string.lower(mode)

    if mode == "type" then
        add(1)
        table.sort(out)
        return out
    end

    add(5)
    add(9)

    if mode == "full" then
        add(1)
    elseif mode == "ext" then
        if L.ext_start then add(L.ext_start - 1) end
    elseif mode == "sni" then
        if L.ext_start then add(L.ext_start - 1) end
        if L.sni_name_start and L.sni_name_len and L.sni_name_len > 2 then
            add(L.sni_name_start + math.floor(L.sni_name_len / 2) - 1)
        end
    end

    if mode == "record" then
        out = { 5 }
    end

    table.sort(out)
    return out
end

function TL.normalize(cuts, n)
    local out, seen = {}, {}
    if type(cuts) ~= "table" or not n then return out end
    for i = 1, #cuts do
        local cut = math.floor(tonumber(cuts[i]) or 0)
        if cut >= 1 and cut <= n - 1 and not seen[cut] then
            seen[cut] = true
            out[#out + 1] = cut
        end
    end
    table.sort(out)
    return out
end

function TL.order(count, disorder)
    local order = {}
    for i = 1, count do order[i] = i end
    if disorder == 1 then
        for i = 1, math.floor(count / 2) do
            local j = count - i + 1
            order[i], order[j] = order[j], order[i]
        end
    end
    return order
end