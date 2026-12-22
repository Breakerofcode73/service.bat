-- fake_split_handshake.lua
-- ============================================================================
--  FAKE SPLIT HANDSHAKE — структурный разрез + ОТРАВЛЕННЫЙ фейк перед каждым
--  сегментом, в котором есть что портить.
--  ЧЕМ ОТЛИЧАЕТСЯ ОТ split_handshake
--  split_handshake просто режет ClientHello по границам заголовков. DPI,
--  который умеет собирать поток, склеит сегменты и всё равно увидит домен.
--  fake_split_handshake перед реальным сегментом отправляет фейковый
--  с тем же seq и той же длиной, но с ИСПОРЧЕННЫМ заголовком:
--      реальный:  16 03 01 00 f0 | 01 00 00 ec | ...тело ClientHello...
--      фейк:      16 03 01 ff ff | 01 00 ff ff | ...то же тело...
--                 ^^^^^^^^^^^^^   ^^^^^^^^^^^
--                 длина записи    длина handshake
--                 = 65535          = 16777215
--  DPI видит фейк первым и запоминает: «идёт запись длиной 65535 байт».
--  Дальше он ждёт продолжения, которого не будет, и разбор потока у него
--  ломается. Настоящие байты приходят следом и попадают в уже испорченное
--  состояние разбора.
--  ПОЧЕМУ СЕРВЕР НЕ ЛОМАЕТСЯ
--  Фейк уходит с ЗАВЕДОМО НЕВЕРНОЙ контрольной суммой (badsum) и низким TTL.
--  Первое отбрасывает его на стороне сервера, второе — обычно ещё в пути.
--  До DPI, который стоит рядом с клиентом, фейк при этом доходит.
--  На Windows badsum может быть пересчитан оффлоадом сетевой карты, поэтому
--  рекомендуется дополнительно задавать :tcp_ts=-600000 — независимая причина
--  для сервера выбросить фейк (PAWS).
--  РЕЖИМЫ ОТРАВЛЕНИЯ (:fake_mode=)
--    len     портит ДЛИНУ записи и ДЛИНУ handshake  (ПО УМОЛЧАНИЮ)
--    type    меняет content type 0x16 -> 0x17 (application data)
--    ver     меняет версию записи на 0x0301
--    hs      меняет тип handshake 0x01 -> 0x02 (ServerHello)
--    mix     чередует len/type/ver/hs по сегментам
--    zero    зануляет все байты заголовков, попавшие в сегмент
--  АРГУМЕНТЫ
--    :mode=...          где резать (см. split_handshake), по умолч. handshake
--                       для сокрытия домена нужен mode=sni или mode=ext
--    :fake_mode=...     что портить в фейке, по умолч. len
--    :fake_ttl=N        TTL фейка (1..255, по умолчанию 8)
--    :fake_repeats=N    сколько раз повторить фейк (1..8, по умолчанию 1)
--    :fake_first=0      отправить фейк ПОСЛЕ реального сегмента
--    :fake_body=1       слать фейк и для сегментов без заголовков
--                       (бессмысленно: там фейк = копия реальных данных)
--    :seqovl=N          перекрытие перед вторым сегментом
--    :disorder=1        порядок сегментов в обратном порядке
--    :fallback=1        если payload не TLS — резать как обычный split
--    :minlen=N          минимальная длина payload (по умолчанию 10)
--    :nodrop=1          не глотать оригинальный пакет
--  ЗАВИСИМОСТИ: zapret-lib.lua, desync_util.lua (DU), tls_layout.lua (TL).
--  Порядок: zapret-lib -> zapret-antidpi -> desync_util -> tls_layout ->
--  этот файл. split_handshake.lua не требуется.
-- ============================================================================

-- ---------------------------------------------------------------- отравление

-- Записать bytes в data начиная с 1-based позиции pos.
local function fsh_patch(data, pos, bytes)
    if not pos or pos < 1 then return data end
    local n = #data
    if pos > n then return data end
    local stop = pos + #bytes - 1
    if stop > n then
        bytes = string.sub(bytes, 1, n - pos + 1)
        if #bytes == 0 then return data end
    end
    return string.sub(data, 1, pos - 1) .. bytes .. string.sub(data, pos + #bytes)
end

-- Поля заголовков TLS в координатах ПОТОКА (1-based).
-- Каждое поле описано как { pos, bytes, kind }.
-- ВАЖНО: длина bytes должна точно совпадать с длиной поля, иначе патч
-- затрёт соседнее поле, принадлежащее другому сегменту.
local function fsh_fields()
    return {
        { pos = 1, bytes = "\x17",         kind = "type" },   -- content type
        { pos = 2, bytes = "\x03\x01",     kind = "ver"  },   -- версия записи
        { pos = 4, bytes = "\xFF\xFF",     kind = "len"  },   -- длина записи
        { pos = 6, bytes = "\x02",         kind = "hs"   },   -- тип handshake
        { pos = 7, bytes = "\xFF\xFF\xFF", kind = "len"  },   -- длина handshake
    }
end

-- Испортить заголовки, попавшие в сегмент.
--   payload   — кусок потока
--   off       — 0-based смещение этого куска в потоке
--   mode      — режим отравления
--   index     — номер сегмента (для mix)
-- Возвращает (новый payload, сколько полей испорчено).
-- Поле портится только если оно ПОЛНОСТЬЮ попало в сегмент: иначе мы бы
-- разорвали заголовок между фейком и реальными данными.
local function fsh_poison(payload, off, mode, index)
    local n = #payload
    if n == 0 then return payload, 0 end
    local fields = fsh_fields()

    local first = off + 1          -- 1-based позиция первого байта сегмента
    local last = off + n           -- 1-based позиция последнего байта

    -- Для mix выбираем режим по номеру сегмента, чтобы соседние сегменты
    -- портили РАЗНЫЕ поля: так DPI ломается с нескольких сторон сразу.
    local active = mode
    if mode == "mix" then
        local cycle = { "len", "type", "ver", "hs" }
        active = cycle[((index or 1) - 1) % #cycle + 1]
    end

    local patched = payload
    local count = 0

    for _, field in ipairs(fields) do
        local fpos = field.pos
        local fstop = field.pos + #field.bytes - 1
        -- Поле должно целиком лежать внутри сегмента.
        if fpos >= first and fstop <= last then
            local apply = false
            if active == "zero" then
                apply = true
            elseif active == "len" then
                apply = (field.kind == "len")
            elseif active == "type" then
                apply = (field.kind == "type")
            elseif active == "ver" then
                apply = (field.kind == "ver")
            elseif active == "hs" then
                apply = (field.kind == "hs")
            else
                -- Неизвестный режим: ведём себя как len (самый безопасный).
                apply = (field.kind == "len")
            end
            if apply then
                local bytes = field.bytes
                if active == "zero" then
                    bytes = string.rep("\0", #field.bytes)
                end
                patched = fsh_patch(patched, fpos - off, bytes)
                count = count + 1
            end
        end
    end

    return patched, count
end

-- ---------------------------------------------------------------- опции фейка

-- Опции отправки фейка: гарантированно битая контрольная сумма и низкий TTL.
-- Копируем desync.arg, чтобы не менять оригинальные аргументы стратегии.
local function fsh_fake_opts(desync, ttl, repeats)
    local opts = DU.opts_fake(desync)
    opts.reconstruct = opts.reconstruct or {}
    -- badsum обязателен: иначе сервер может принять фейк за настоящие данные.
    opts.reconstruct.badsum = true

    local fool = {}
    if type(desync.arg) == "table" then
        for k, v in pairs(desync.arg) do fool[k] = v end
    end
    fool.ip_ttl = ttl
    fool.ip6_ttl = ttl
    opts.fooling = fool

    opts.rawsend = opts.rawsend or {}
    -- Ровно один раз: повторы задаются отдельным аргументом fake_repeats.
    -- Без этого повторы применились бы дважды (цикл x rawsend.repeats).
    opts.rawsend.repeats = 1

    -- Фрагментация фейка не нужна и только мешает: DPI должен увидеть
    -- цельный сегмент с испорченным заголовком.
    opts.ipfrag = {}

    return opts, repeats
end

-- ---------------------------------------------------------------- точка входа

-- --lua-desync=fake_split_handshake[:mode=...][:fake_mode=...]
function fake_split_handshake(ctx, desync)
    -- Обязано быть ДО DU.begin_tcp: иначе части уже отправленного reasm
    -- уйдут оригиналом и DPI получит чистый ClientHello с целым SNI.
    if replay_drop(desync) then return VERDICT_DROP end

    local minlen = DU.num(desync, "minlen", 10, 10, 65535)
    local data = DU.begin_tcp(ctx, desync, { minlen = minlen })
    if not data then return VERDICT_PASS end
    local n = #data

    local mode = (DU.str(desync, "mode", "handshake") or "handshake"):lower()
    local cuts
    local explicit_pos = DU.str(desync, "pos", nil)

    if explicit_pos then
        -- Явные позиции: DU.cuts уже вычитает 1, маркеры как у multisplit.
        cuts = DU.cuts(desync, data, explicit_pos, true)
    else
        cuts = TL.cuts(data, mode)
        if #cuts == 0 then
            local fallback = DU.flag(desync, "fallback", true)
            if fallback then
                cuts = DU.cuts(desync, data, "1,midsld", true)
                DU.log("not TLS; fallback to generic split, cuts=" .. #cuts)
            end
        end
    end

    cuts = TL.normalize(cuts, n)
    if #cuts == 0 then
        DU.log("no usable cut points; passing original")
        return VERDICT_PASS
    end

    local seqovl = DU.num(desync, "seqovl", 0, 0, 1024)
    local segments = DU.split(data, cuts, seqovl)
    if #segments < 2 then
        DU.log("split produced " .. #segments .. " segment(s); passing original")
        return VERDICT_PASS
    end

    local fake_mode = (DU.str(desync, "fake_mode", "len") or "len"):lower()
    local fake_ttl = DU.num(desync, "fake_ttl", 8, 1, 255)
    local fake_repeats = DU.num(desync, "fake_repeats", 1, 1, 8)
    local fake_first = DU.flag(desync, "fake_first", true)
    local fake_body = DU.flag(desync, "fake_body", false)
    local disorder = DU.num(desync, "disorder", 0, 0, 1)
    local order = TL.order(#segments, disorder)

    local opts_fake = fsh_fake_opts(desync, fake_ttl, fake_repeats)
    local opts_real = DU.opts_real(desync)
    local poisoned_total = 0

    for _, index in ipairs(order) do
        local segment = segments[index]
        local fake_payload, poisoned = fsh_poison(
            segment.part, segment.off, fake_mode, index)
        poisoned_total = poisoned_total + poisoned

        -- Фейк имеет смысл только если в сегменте есть что портить.
        -- Сегменты без заголовков (тело) по умолчанию идут без фейка:
        -- подменять там нечего, а лишний пакет только тратит полосу.
        local send_fake = (poisoned > 0) or fake_body

        local function emit_fake()
            if not send_fake then return true end
            for _ = 1, fake_repeats do
                local ok, sent = pcall(rawsend_payload_segmented, desync,
                    fake_payload, segment.off, opts_fake)
                if not ok or not sent then
                    DU.log("fake send failed at index " .. index)
                    return false
                end
            end
            return true
        end

        local function emit_real()
            local ok, sent = pcall(rawsend_payload_segmented, desync,
                segment.part, segment.off, opts_real)
            if not ok or not sent then
                DU.log("real send failed at index " .. index)
                return false
            end
            return true
        end

        if fake_first then
            if not emit_fake() then return VERDICT_PASS end
            if not emit_real() then return VERDICT_PASS end
        else
            if not emit_real() then return VERDICT_PASS end
            if not emit_fake() then return VERDICT_PASS end
        end
    end

    DU.log(string.format(
        "mode=%s fake_mode=%s cuts=%d segs=%d poisoned=%d ttl=%d repeats=%d",
        mode, fake_mode, #cuts, #segments, poisoned_total, fake_ttl,
        fake_repeats))

    return DU.finish(ctx, desync)
end