-- split_handshake.lua
-- ============================================================================
--  SPLIT HANDSHAKE — разрез TLS-рукопожатия по СТРУКТУРНЫМ границам.
--  РЕЖИМЫ (:mode=)
--    type       разрез после 1-го байта
--    record     разрез после 5-го байта
--    handshake  разрезы 5 и 9 (по умолчанию)
--    full       разрезы 1, 5, 9
--    ext        разрезы 5, 9 и перед первым расширением
--    sni        разрезы 5, 9, перед расширениями и ВНУТРИ имени SNI
--    pos=...    явные позиции (как у multisplit), mode игнорируется
--  ПРОЧИЕ АРГУМЕНТЫ
--    :seqovl=N :disorder=1 :fallback=0|1 :minlen=N :nodrop=1 :payload=...
--  ЗАВИСИМОСТИ: zapret-lib.lua, desync_util.lua (DU), tls_layout.lua (TL).
-- ============================================================================

-- --lua-desync=split_handshake[:mode=...][:seqovl=N][:disorder=1]
function split_handshake(ctx, desync)
    if replay_drop(desync) then return VERDICT_DROP end

    local minlen = DU.num(desync, "minlen", 10, 10, 65535)
    local data = DU.begin_tcp(ctx, desync, { minlen = minlen })
    if not data then return VERDICT_PASS end
    local n = #data

    local mode = (DU.str(desync, "mode", "handshake") or "handshake"):lower()
    local cuts
    local explicit_pos = DU.str(desync, "pos", nil)

    if explicit_pos then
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

    local disorder = DU.num(desync, "disorder", 0, 0, 1)
    local order = TL.order(#segments, disorder)

    DU.log(string.format("mode=%s cuts=%d segs=%d seqovl=%d disorder=%d",
        mode, #cuts, #segments, seqovl, disorder))

    local opts_real = DU.opts_real(desync)
    for _, index in ipairs(order) do
        local segment = segments[index]
        local ok, sent = pcall(rawsend_payload_segmented, desync,
            segment.part, segment.off, opts_real)
        if not ok or not sent then
            DU.log("segment send failed at index " .. index .. "; passing original")
            return VERDICT_PASS
        end
    end

    return DU.finish(ctx, desync)
end