-- desync_util.lua
-- ============================================================================
--  Общая библиотека помощников для всех модулей обхода.
--  ЗАЧЕМ: каждый новый --lua-desync иначе писал бы 15 строк одинаковых
--  проверок (tcp? направление? payload? replay_first?), и в каждом модуле
--  они были бы написаны чуть по-разному. Отсюда падения на краевых случаях:
--  nil-payload, пустой reasm_data, отсутствующий блоб, несуществующая позиция.
--  Здесь всё это собрано в одном месте, один раз и правильно.
--  ЗАГРУЗКА: после zapret-lib.lua и zapret-antidpi.lua.
--  Экспортирует ОДНУ глобальную таблицу DU — чтобы не конфликтовать с
--  остальными файлами бандла.
--  Соглашение: все функции НИКОГДА не бросают ошибку на плохих данных,
--  а возвращают nil/false. Ошибка внутри --lua-desync рвёт обработку пакета
--  целиком, поэтому «тихо не сработать» всегда лучше, чем «упасть».
-- ============================================================================

DU = {}

-- ---------------------------------------------------------------- числа/флаги

-- Числовой аргумент с зажимом в диапазон. Мусор -> def.
function DU.num(desync, key, def, lo, hi)
    local v = desync and desync.arg and desync.arg[key]
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then
        n = def
    end
    if n == nil then return nil end
    n = math.floor(n)
    if lo and n < lo then n = lo end
    if hi and n > hi then n = hi end
    return n
end

-- Булев аргумент. Принимает 0/1, true/false, "0"/"1", "no"/"yes", "off"/"on".
-- Отсутствие аргумента -> def.
function DU.flag(desync, key, def)
    local v = desync and desync.arg and desync.arg[key]
    if v == nil or v == "" then return def end
    if v == false or v == 0 then return false end
    if v == true or v == 1 then return true end
    local s = tostring(v):lower()
    if s == "0" or s == "false" or s == "no" or s == "off" then return false end
    if s == "1" or s == "true" or s == "yes" or s == "on" then return true end
    return def
end

-- Строковый аргумент, пустая строка -> def.
function DU.str(desync, key, def)
    local v = desync and desync.arg and desync.arg[key]
    if v == nil or v == "" then return def end
    return tostring(v)
end

-- ---------------------------------------------------------------- протокол

function DU.is_tcp(desync)
    return desync and desync.dis and desync.dis.tcp ~= nil
end

function DU.is_udp(desync)
    return desync and desync.dis and desync.dis.udp ~= nil
end

function DU.is_ip4(desync)
    return desync and desync.dis and desync.dis.ip ~= nil
end

function DU.is_ip6(desync)
    return desync and desync.dis and desync.dis.ip6 ~= nil
end

function DU.l7(desync)
    return (desync and desync.l7payload) or "unknown"
end

-- Реальные данные потока: сначала reasm (собранный поток), потом пакет.
-- Возвращает string или nil. Никогда не бросает.
function DU.payload(desync)
    local data = desync and desync.reasm_data
    if type(data) == "string" and #data > 0 then return data end
    data = desync and desync.dis and desync.dis.payload
    if type(data) == "string" and #data > 0 then return data end
    return nil
end

-- ---------------------------------------------------------------- TTL / fooling

-- Установить TTL/HL напрямую в диссекте (не через apply_fooling, чтобы
-- не зависеть от аргументов командной строки).
function DU.set_ttl(dis, ttl)
    if not dis or not ttl then return end
    if dis.ip then
        dis.ip.ip_ttl = ttl
    elseif dis.ip6 then
        dis.ip6.ip6_hlim = ttl
    end
end

-- TTL из аргумента ip_ttl, иначе def.
function DU.ttl(desync, def)
    return DU.num(desync, "ip_ttl", def, 1, 255)
end

-- Случайный TTL в «правдоподобном» диапазоне (по умолчанию 6..9).
function DU.rand_ttl(desync, lo, hi)
    local a = DU.num(desync, "ip_ttl", nil, 1, 255)
    if a then return a end
    lo = lo or 6
    hi = hi or 9
    if hi < lo then hi = lo end
    return math.random(lo, hi)
end

-- ---------------------------------------------------------------- позиции разреза

-- Превращает результат resolve_multi_pos (НАЧАЛА сегментов, 1-based) в
-- список ПОСЛЕДНИХ БАЙТОВ сегментов (то есть точек разреза), отсортированный,
-- без дубликатов и без значений вне [1, #data-1].
-- Это ровно та семантика, которую ожидает цикл
--     for i = 1, #cuts + 1 do stop = cuts[i] or #data ...
-- и на которой в старых модулях была ошибка на 1 байт.
function DU.cuts(desync, data, spec, fallback_mid)
    local cuts, seen = {}, {}
    if type(data) ~= "string" or #data < 2 then return cuts end
    local maxcut = #data - 1
    local ok, positions = pcall(resolve_multi_pos, data, DU.l7(desync), spec)
    if ok and type(positions) == "table" then
        for _, raw in ipairs(positions) do
            local start = tonumber(raw)
            if start then
                local cut = math.floor(start) - 1
                if cut >= 1 and cut <= maxcut and not seen[cut] then
                    seen[cut] = true
                    cuts[#cuts + 1] = cut
                end
            end
        end
    end
    table.sort(cuts)
    if #cuts == 0 and fallback_mid and #data >= 4 then
        cuts[1] = math.floor(#data / 2)
    end
    return cuts
end

-- Разрезать data по списку cuts -> массив { {part=..., off=...}, ... }
-- seqovl добавляет перекрытие ПЕРЕД вторым сегментом. Без ovl_pattern
-- префикс берётся из настоящих данных (обманного эффекта не даёт),
-- с ovl_pattern — заполняется паттерном, как в штатном multisplit.
function DU.split(data, cuts, seqovl, ovl_pattern)
    local segments = {}
    if type(data) ~= "string" or #data == 0 then return segments end
    local start = 1
    for i = 1, #cuts + 1 do
        local stop = cuts[i] or #data
        if stop > #data then stop = #data end
        local part = string.sub(data, start, stop)
        local off = start - 1
        if i == 2 and seqovl and seqovl > 0 and off > 0 then
            local ovl = math.min(seqovl, off)
            local prefix
            if ovl_pattern then
                local ok, p = pcall(pattern, ovl_pattern, 1, ovl)
                prefix = (ok and p) or string.sub(data, off - ovl + 1, off)
            else
                prefix = string.sub(data, off - ovl + 1, off)
            end
            part = prefix .. part
            off = off - ovl
        end
        if #part > 0 then
            segments[#segments + 1] = { part = part, off = off }
        end
        start = stop + 1
    end
    return segments
end

-- ---------------------------------------------------------------- отправка

-- Базовые опции для отправки РЕАЛЬНЫХ данных (без искажений).
-- repeats здесь нет намеренно: оригинал всегда уходит один раз.
function DU.opts_real(desync)
    return {
        rawsend = rawsend_opts_base(desync),
        reconstruct = {},
        ipfrag = {},
        ipid = desync.arg,
        fooling = { tcp_ts_up = desync.arg and desync.arg.tcp_ts_up },
    }
end

-- Опции для отправки ФЕЙКА (с искажениями из desync.arg).
function DU.opts_fake(desync)
    return {
        rawsend = rawsend_opts(desync),
        reconstruct = reconstruct_opts(desync),
        ipfrag = {},
        ipid = desync.arg,
        fooling = desync.arg,
    }
end

-- Отправить массив сегментов реальными данными. false при первой неудаче.
function DU.send_segments(desync, segments, opts)
    opts = opts or DU.opts_real(desync)
    for i = 1, #segments do
        local seg = segments[i]
        local ok, sent = pcall(rawsend_payload_segmented, desync, seg.part, seg.off, opts)
        if not ok or not sent then
            DU.log("send_segments: failed at segment " .. i .. " off=" .. tostring(seg.off))
            return false
        end
    end
    return true
end

-- Отправить фейковый пакет из диссекта dis с payload.
-- repeats=0 или nil -> один раз. Возвращает true/false, никогда не бросает.
function DU.send_fake(desync, dis, payload, repeats, badsum)
    if not dis then return false end
    dis.payload = payload or dis.payload or ""
    local ok_fool = pcall(apply_fooling, desync, dis)
    if not ok_fool then
        DU.log("send_fake: apply_fooling failed")
        return false
    end
    local opts = desync_opts(desync)
    opts.reconstruct.badsum = (badsum ~= false)
    if repeats and repeats > 0 then opts.rawsend.repeats = repeats end
    local ok, res = pcall(rawsend_dissect_ipfrag, dis, opts)
    if not ok or res == false then
        DU.log("send_fake: rawsend failed")
        return false
    end
    return true
end

-- Заполнить фейковый payload повтором паттерна до нужной длины.
-- Никогда не бросает: при плохом паттерне вернёт нули.
function DU.fill(pat, len)
    if not len or len <= 0 then return "" end
    if type(pat) == "string" and #pat > 0 then
        local ok, out = pcall(pattern, pat, 1, len)
        if ok and type(out) == "string" and #out == len then return out end
    end
    return string.rep("\0", len)
end

-- Получить блоб по имени безопасно: nil вместо ошибки.
function DU.blob(desync, name)
    if type(name) ~= "string" or #name == 0 then return nil end
    local ok, b = pcall(blob, desync, name)
    if ok and type(b) == "string" and #b > 0 then return b end
    return nil
end

-- ---------------------------------------------------------------- состояние

-- Хранилище состояния, привязанное к соединению (conntrack).
-- Возвращает таблицу или nil, если conntrack недоступен.
function DU.state(desync)
    if not desync or not desync.track then return nil end
    local ls = desync.track.lua_state
    if type(ls) ~= "table" then
        ls = {}
        desync.track.lua_state = ls
    end
    return ls
end

-- Счётчик в хранилище соединения: DU.counter(ls, "name", 1) -> новое значение.
function DU.counter(ls, name, delta)
    if not ls then return 0 end
    ls[name] = (tonumber(ls[name]) or 0) + (delta or 1)
    return ls[name]
end

-- ---------------------------------------------------------------- логирование

local LOG_TAG = "DU"

-- DLOG с префиксом. Молчит, если b_debug выключен.
function DU.log(msg)
    if b_debug and DLOG then
        DLOG(LOG_TAG .. ": " .. tostring(msg))
    end
end

function DU.log_err(msg)
    if DLOG_ERR then DLOG_ERR(LOG_TAG .. ": " .. tostring(msg))
    elseif DLOG then DLOG(LOG_TAG .. " ERR: " .. tostring(msg)) end
end

-- ---------------------------------------------------------------- каркас

-- Стандартный набор проверок в начале TCP-стратегии.
-- Возвращает data (string) если можно работать, иначе nil.
-- side-эффекты: direction_cutoff_opposite, replay_drop/replay_first.
-- ВАЖНО: вызывающая функция обязана сама проверить replay_drop ДО вызова
-- этого хелпера и вернуть VERDICT_DROP, иначе части уже отправленного
-- reasm уйдут оригиналом и DPI получит чистую копию сообщения.
function DU.begin_tcp(ctx, desync, opts)
    opts = opts or {}
    if not DU.is_tcp(desync) then return nil end
    direction_cutoff_opposite(ctx, desync)
    if not direction_check(desync) then return nil end
    if desync.arg and desync.arg.payload and not payload_check(desync) then return nil end
    if opts.l7 and DU.l7(desync) ~= opts.l7 then return nil end
    if replay_drop(desync) then return nil end
    if not replay_first(desync) then return nil end
    local data = DU.payload(desync)
    if not data then return nil end
    local minlen = opts.minlen or 1
    if #data < minlen then return nil end
    return data
end

-- Стандартное завершение успешной стратегии.
-- Возвращает вердикт: DROP (пакет уже отправлен нами) либо PASS при nodrop.
function DU.finish(ctx, desync)
    replay_drop_set(desync)
    instance_cutoff_shim(ctx, desync)
    if desync.arg and desync.arg.nodrop then return VERDICT_PASS end
    return VERDICT_DROP
end

-- Завершение без cutoff: стратегия может сработать ещё раз в этом потоке.
function DU.finish_keep(ctx, desync)
    replay_drop_set(desync)
    if desync.arg and desync.arg.nodrop then return VERDICT_PASS end
    return VERDICT_DROP
end

-- ---------------------------------------------------------------- утилиты

-- Безопасный bitor для случаев, когда C-глобал недоступен.
-- В winws2 bitor есть всегда; это страховка для автономных тестов.
function DU.bor(a, b)
    if type(bitor) == "function" then return bitor(a, b) end
    local r, w = 0, 1
    a, b = math.floor(a or 0), math.floor(b or 0)
    while a > 0 or b > 0 do
        if (a % 2) == 1 or (b % 2) == 1 then r = r + w end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        w = w * 2
    end
    return r
end

-- Проверить, что строка похожа на полный TLS ClientHello.
function DU.is_full_clienthello(data)
    if type(data) ~= "string" or #data < 6 then return false end
    local b1, b2 = string.byte(data, 1, 2)
    if b1 ~= 0x16 or b2 ~= 0x03 then return false end
    local rlen = (string.byte(data, 4) or 0) * 256 + (string.byte(data, 5) or 0)
    if rlen < 1 then return false end
    return #data >= 5 + rlen
end

-- Первые N байт payload в hex — для отладки.
function DU.hex(data, n)
    if type(data) ~= "string" then return "" end
    n = math.min(n or 16, #data)
    local out = {}
    for i = 1, n do out[i] = string.format("%02X", string.byte(data, i)) end
    return table.concat(out, " ")
end