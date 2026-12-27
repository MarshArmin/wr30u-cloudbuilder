module("luci.controller.fwx_dashboard", package.seeall)

function index()
	entry({"admin", "fwx_dashboard"}, cbi("fwx_dashboard/dashboard", {hideapplybtn=true, hidesavebtn=true, hideresetbtn=true}),
	 _("Dashboard"), 1).leaf = true
	
	entry({"admin", "dashboard_api", "get_dashboard_common"}, call("get_dashboard_common")).leaf = true
	entry({"admin", "dashboard_api", "get_init_status"}, call("get_init_status")).leaf = true
	entry({"admin", "dashboard_api", "set_init_status"}, call("set_init_status")).leaf = true
	entry({"admin", "dashboard_api", "get_daily_top_users"}, call("get_daily_top_users")).leaf = true
	entry({"admin", "dashboard_api", "get_active_users"}, call("get_active_users")).leaf = true
	entry({"admin", "dashboard_api", "get_app_type_stats"}, call("get_app_type_stats")).leaf = true
end


-- Traffic accounting via nlbwmon (conntrack based, sees HW-offloaded flows).
-- fwx counts on the CPU forwarding path, so PPE/WED offload bypasses it.
-- Only IPv4 LAN is aggregated: IPv6 PPE counters are garbage on MT7981.
local function nlbw_traffic()
	local json = require "luci.jsonc"
	local utl = require "luci.util"

	local name_by_mac, name_by_ip = {}, {}
	local registry = {}
do local f = io.open("/etc/hostnames.json", "r")
  if f then local c = f:read("*a"); f:close()
    for k, v in c:gmatch('"([0-9A-Fa-f:]+)"%s*:%s*"([^"]+)"') do registry[k:upper()] = v end
  end
end
local function remember(mac, ip, nickname, hostname)
		local name = nil
		if mac and registry[mac:upper()] then name = registry[mac:upper()]
		elseif nickname and nickname ~= "" then name = nickname
		elseif hostname and hostname ~= "" and hostname ~= "*" then name = hostname end
		if not name then return end
		name = name:gsub("iQ00", "iQOO")
		if mac and mac ~= "" then name_by_mac[mac:lower()] = name end
		if ip and ip ~= "" then name_by_ip[ip] = name end
	end

	local resp = utl.ubus("fwx", "common",
		{api = "get_active_users", data = {count = 50}})
	if resp and resp.code == 2000 and resp.data and resp.data.users then
		for _, u in ipairs(resp.data.users) do
			remember(u.mac, u.ip, u.nickname, u.hostname)
		end
	end
	local leases = io.open("/tmp/dhcp.leases", "r")
	if leases then
		for line in leases:lines() do
			local _, mac, ip, host = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
			if mac and not name_by_mac[mac:lower()] then
				remember(mac, ip, nil, host)
			end
		end
		leases:close()
	end

	local pipe = io.popen("nlbw -c json -g mac,ip 2>/dev/null")
	if not pipe then return nil end
	local raw = pipe:read("*a")
	pipe:close()
	if not raw or raw == "" then return nil end
	local parsed = json.parse(raw)
	if not parsed or not parsed.data then return nil end

	local merged, order = {}, {}
	local total_up, total_down = 0, 0
	for _, row in ipairs(parsed.data) do
		local mac, ip = row[1], row[2]
		local down, up = tonumber(row[4]) or 0, tonumber(row[6]) or 0
		if ip and (ip:match("^192%.168%.1%.%d+$") or ip:find(":"))
				and mac and mac ~= "00:00:00:00:00:00" then
			local name = name_by_mac[mac:lower()] or name_by_ip[ip] or ip
			-- merge random-MAC records of the same device by name
			local key = name:lower():gsub("iq00", "iqoo")
			if not merged[key] then
				merged[key] = {
					mac = mac, ip = ip,
					hostname = (name ~= ip) and name or "",
					nickname = (name ~= ip) and name or "",
					up_bytes = 0, down_bytes = 0, total_bytes = 0
				}
				table.insert(order, merged[key])
			end
			merged[key].up_bytes = merged[key].up_bytes + up
			merged[key].down_bytes = merged[key].down_bytes + down
			merged[key].total_bytes = merged[key].total_bytes + up + down
			total_up = total_up + up
			total_down = total_down + down
		end
	end
	if #order == 0 then return nil end
	table.sort(order, function(a, b) return a.total_bytes > b.total_bytes end)
	return order, total_up, total_down
end

-- Realtime WAN rate from pppoe-wan counters (kernel netdev stats include
-- HW-offloaded flows; fwx interface_traffic misses them like its totals).
local function realtime_traffic()
	local rx, tx
	local f = io.open("/proc/net/dev", "r")
	if f then
		for line in f:lines() do
			local a, b = line:match("^%s*pppoe%-wan:%s*(%d+)%s+%d+%s+%d+%s+%d+%s+%d+%s+%d+%s+%d+%s+%d+%s+(%d+)")
			if a then rx, tx = tonumber(a), tonumber(b) end
		end
		f:close()
	end
	if not rx then return nil end
	local now = os.time()
	local hist, last_t, last_rx, last_tx = {}, nil, nil, nil
	local sf = io.open("/tmp/fwx_dashboard_traffic.state", "r")
	if sf then
		for line in sf:lines() do
			local t, r, x = line:match("^last (%d+) (%d+) (%d+)$")
			if t then last_t, last_rx, last_tx = tonumber(t), tonumber(r), tonumber(x)
			else local u, d = line:match("^(%d+) (%d+)$")
				if u then hist[#hist + 1] = {up = tonumber(u), down = tonumber(d)} end
			end
		end
		sf:close()
	end
	if last_t and now == last_t then
		return {interface = "wan", traffic = hist}
	end
	if last_t and now > last_t and rx >= last_rx and tx >= last_tx and now - last_t <= 30 then
		local dt = now - last_t
		hist[#hist + 1] = {up = math.floor((tx - last_tx) / dt), down = math.floor((rx - last_rx) / dt)}
	else
		hist = {}
	end
	while #hist > 60 do table.remove(hist, 1) end
	local out = io.open("/tmp/fwx_dashboard_traffic.state", "w")
	if out then
		out:write(string.format("last %d %.0f %.0f\n", now, rx, tx))
		for _, h in ipairs(hist) do out:write(string.format("%.0f %.0f\n", h.up, h.down)) end
		out:close()
	end
	return {interface = "wan", traffic = hist}
end

function get_dashboard_common()
	local json = require "luci.jsonc"
	local utl = require "luci.util"
	
	luci.http.prepare_content("application/json")
	
	local req_obj = {}
	req_obj.api = "get_dashboard_common"
	req_obj.CopyRight = "www.fanchmwrt.com"
	req_obj.data = {}
	
	local resp_obj = utl.ubus("fwx", "common", req_obj)
	
	if resp_obj and resp_obj.code == 2000 and resp_obj.data then
		local users, total_up, total_down = nlbw_traffic()
		if users and resp_obj.data.system_status then
			resp_obj.data.system_status.flow = {
				today_up = math.floor(total_up / 1024),
				today_down = math.floor(total_down / 1024)
			}
		end
		if resp_obj.data.active_app and resp_obj.data.active_app.list then
			local seen, dedup = {}, {}
			for _, a in ipairs(resp_obj.data.active_app.list) do
				local k = a.name or tostring(a.id)
				if not seen[k] then seen[k] = true; dedup[#dedup + 1] = a end
			end
			resp_obj.data.active_app.list = dedup
			resp_obj.data.active_app.total = #dedup
			resp_obj.data.active_app.online_total = #dedup
		end
		local rt = realtime_traffic()
		if rt then resp_obj.data.interface_traffic = rt end
		luci.http.write_json(resp_obj.data)
	else
		luci.http.write_json({
			system_status = {},
			network_status = {},
			active_app = {total = 0, list = {}},
			interface_traffic = {interface = "wan", traffic = {}}
		})
	end
end

function get_init_status()
	local utl = require "luci.util"
	luci.http.prepare_content("application/json")

	local req_obj = {}
	req_obj.api = "get_init_status"
	req_obj.data = {}

	local resp_obj = utl.ubus("fwx", "common", req_obj)
	if resp_obj and resp_obj.code == 2000 and resp_obj.data then
		luci.http.write_json(resp_obj.data)
	else
		luci.http.write_json({init_status = 1})
	end
end

function set_init_status()
	local utl = require "luci.util"
	luci.http.prepare_content("application/json")

	local req_obj = {}
	req_obj.api = "set_init_status"
	req_obj.data = { init_status = 1 }

	local resp_obj = utl.ubus("fwx", "common", req_obj)
	if resp_obj and resp_obj.code == 2000 and resp_obj.data then
		luci.http.write_json(resp_obj.data)
	else
		luci.http.write_json({init_status = 0})
	end
end

function get_daily_top_users()
	local json = require "luci.jsonc"
	local utl = require "luci.util"
	
	luci.http.prepare_content("application/json")
	
	local req_obj = {}
	req_obj.api = "get_daily_top_users"
	req_obj.data = {}
	
	local users = nlbw_traffic()
	if users then
		local top = {}
		for i = 1, math.min(8, #users) do top[i] = users[i] end
		local now = os.date("*t")
		luci.http.write_json({
			date = os.time({year = now.year, month = now.month,
				day = now.day, hour = 0, min = 0, sec = 0}),
			total_count = #users,
			users = top
		})
		return
	end

	local resp_obj = utl.ubus("fwx", "common", req_obj)

	if resp_obj and resp_obj.code == 2000 and resp_obj.data then
		luci.http.write_json(resp_obj.data)
	else
		luci.http.write_json({
			date = 0,
			total_count = 0,
			users = {}
		})
	end
end

function get_active_users()
	local json = require "luci.jsonc"
	local utl = require "luci.util"
	
	luci.http.prepare_content("application/json")
	
	local req_obj = {}
	req_obj.api = "get_active_users"
	req_obj.data = {}
	
	local count = luci.http.formvalue("count")
	if count then
		req_obj.data.count = tonumber(count) or 8
	else
		req_obj.data.count = 8
	end
	
	local resp_obj = utl.ubus("fwx", "common", req_obj)
	
	if resp_obj and resp_obj.code == 2000 and resp_obj.data then
		luci.http.write_json(resp_obj.data)
	else
		luci.http.write_json({
			total_count = 0,
			users = {}
		})
	end
end

function get_app_type_stats()
	local json = require "luci.jsonc"
	local utl = require "luci.util"
	
	luci.http.prepare_content("application/json")
	
	local stat_type = luci.http.formvalue("type") or "hourly"
	
	local req_obj = {}
	req_obj.api = "get_global_app_type_stats"
	req_obj.data = {
		type = stat_type,
		limit = 10
	}
	
	local resp_obj = utl.ubus("fwx", "common", req_obj)
	
	if resp_obj and resp_obj.code == 2000 and resp_obj.data then
		luci.http.write_json(resp_obj.data)
	else
		luci.http.write_json({
			type = stat_type,
			limit = 10,
			total_count = 0,
			types = {}
		})
	end
end
