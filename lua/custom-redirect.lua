-- Name        : custom-redirect.lua
-- Author      : 7rozen
-- Date        : 2026.07.19
-- GitHub      : https://github.com/7rozen/zapret-asterios
-- Description : Lua модуль для перенаправления трафика на заданный IP-адрес.

local redirect_ip = nil
local redirect_initialized = false
local is_file = false
local conn_table = {} -- key: source IP:port; value: { original IP, redirect IP }
local IDX_ORIGINAL = 1
local IDX_REDIRECT = 2

local function read_ip_from_file(path)
    local f = io.open(path, "r")
    if f then
        local line = f:read("*l")
        f:close()
        if line then
            return pton(line)
        end
    end
end

local function update_redirect_ip(ip_or_path)
    local ip = is_file and read_ip_from_file(ip_or_path) or pton(ip_or_path)

    if ip and #ip == 4 then
        redirect_ip = ip
        if b_debug then DLOG_CONDUP("custom_redirect: Redirect IP set to " .. ntop(ip)) end
    end
end

local function init_redirect_ip(ip_or_path)
    redirect_initialized = true

    is_file = string.sub(ip_or_path, 1, 9) == "/usr/bin/" or string.sub(ip_or_path, 1, 5) == "/bin/"
    update_redirect_ip(ip_or_path)
end

function custom_redirect(ctx, desync)
    if not desync.arg.ip or not desync.dis.ip or not desync.dis.tcp then
        return VERDICT_PASS
    end

    if not redirect_initialized then
        init_redirect_ip(desync.arg.ip)
    end

    local modified = false
    local key = nil
    if desync.outgoing then
        key = desync.dis.ip.ip_src .. desync.dis.tcp.th_sport
        if bitand(desync.dis.tcp.th_flags, TH_SYN + TH_ACK) == TH_SYN then
            if desync.arg.dynamic then
                update_redirect_ip(desync.arg.ip)
            end

            if redirect_ip and desync.dis.ip.ip_dst ~= redirect_ip then
                conn_table[key] = { desync.dis.ip.ip_dst, redirect_ip }
            end
        end

        if conn_table[key] then
            desync.dis.ip.ip_dst = conn_table[key][IDX_REDIRECT]
            desync.track, desync.outgoing = conntrack_feed(desync.dis)
            modified = true
        end
    else
        key = desync.dis.ip.ip_dst .. desync.dis.tcp.th_dport
        if conn_table[key] and desync.dis.ip.ip_src == conn_table[key][IDX_REDIRECT] then  
            desync.dis.ip.ip_src = conn_table[key][IDX_ORIGINAL]
            desync.track, desync.outgoing = conntrack_feed(desync.dis)
            modified = true
        end
    end

    if bitand(desync.dis.tcp.th_flags, TH_FIN + TH_RST) ~= 0 then
        conn_table[key] = nil
    end

    return modified and VERDICT_MODIFY or VERDICT_PASS
end
