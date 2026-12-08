--- @since 25.6.11
local path_sep = package.config:sub(1, 1)

local get_hovered_path = ya.sync(function(_)
	local is_virtual = (Url(cx.active.current.hovered.url).spec and Url(cx.active.current.hovered.url).spec.is_virtual)
		or (not Url(cx.active.current.hovered.url).spec and Url(cx.active.current.hovered.url).scheme.is_virtual)

	local h = cx.active.current.hovered
	if h then
		local path = tostring(is_virtual and h.url or h.url.path)
		if h.cha.is_dir then
			return path .. path_sep
		end
		return path
	else
		return ""
	end
end)

local get_state_attr = ya.sync(function(state, attr)
	return state[attr]
end)

local set_state_attr = ya.sync(function(state, attr, value)
	state[attr] = value
end)

local set_bookmarks = ya.sync(function(state, path, value)
	state.bookmarks[path] = value
end)

local sort_bookmarks = function(bookmarks, key1, key2, reverse)
	reverse = reverse or false
	table.sort(bookmarks, function(x, y)
		if x[key1] == nil and y[key1] == nil then
			return x[key2] < y[key2]
		elseif x[key1] == nil then
			return false
		elseif y[key1] == nil then
			return true
		else
			return x[key1] < y[key1]
		end
	end)
	if reverse then
		local n = #bookmarks
		for i = 1, math.floor(n / 2) do
			bookmarks[i], bookmarks[n - i + 1] = bookmarks[n - i + 1], bookmarks[i]
		end
	end
	return bookmarks
end

local write_bookmarks = function(file, bookmarks)
	local array = {}
	for _, item in pairs(bookmarks) do
		table.insert(array, item)
	end
	sort_bookmarks(array, "tag", "key", true)
	for _, item in ipairs(array) do
		file:write(string.format("%s\t%s\t%s\n", item.tag, item.path, item.key or ""))
	end
end

local save_to_file = function(mb_path, bookmarks)
	local file = io.open(mb_path, "w")
	if file == nil then
		return
	end
	write_bookmarks(file, bookmarks)
	file:close()
end

local parse_line = function(line)
	line = line:gsub("\r$", "")
	if not line:match("%S") then
		return nil
	end
	if line:match("^%s*#") then
		return nil
	end
	local tag, path, key = line:match("^(.-)\t+(.-)\t+(.*)$")
	if tag == nil then
		return nil, nil, nil, true
	end
	tag = tag:gsub("^%s+", ""):gsub("%s+$", "")
	path = path:gsub("^%s+", ""):gsub("%s+$", "")
	key = key:gsub("^%s+", ""):gsub("%s+$", "")
	if #tag == 0 or #path == 0 then
		return nil, nil, nil, true
	end
	return tag, path, key
end

local fzf_find = function(cli, mb_path, bookmarks, readonly)
	local source = mb_path
	local tmp_path = nil
	if readonly then
		if ya.target_family() == "windows" then
			tmp_path = (os.getenv("TEMP") or os.getenv("TMP") or ".")
				.. "\\yamb-"
				.. os.time()
				.. "-"
				.. math.random(1000000)
				.. ".txt"
		else
			tmp_path = os.tmpname()
		end
		local file = io.open(tmp_path, "w")
		if file == nil then
			ya.notify({
				title = "Bookmarks",
				content = "Cannot create temp file for fzf",
				timeout = 5,
				level = "error",
			})
			return nil
		end
		write_bookmarks(file, bookmarks)
		file:close()
		source = tmp_path
	end
	local result = ""
	local ok, err = pcall(function()
		local permit = (ui.hide or ya.hide)()
		local cmd = string.format('%s < "%s"', cli, source)
		local handle = io.popen(cmd, "r")
		if handle then
			-- strip
			result = string.gsub(handle:read("*all") or "", "^%s*(.-)%s*$", "%1")
			handle:close()
		end
		permit:drop()
	end)
	if tmp_path then
		os.remove(tmp_path)
	end
	if not ok then
		error(err, 0)
	end
	local tag, path, key = parse_line(result or "")
	if tag == nil then
		return nil
	end
	return path
end

local generate_key = function(bookmarks)
	local keys = get_state_attr("keys")
	local key2rank = get_state_attr("key2rank")
	local mb = {}
	for _, item in pairs(bookmarks) do
		if #item.key == 1 and key2rank[item.key] then
			table.insert(mb, item.key)
		end
	end
	if #mb == 0 then
		return keys[1]
	end
	table.sort(mb, function(a, b)
		return key2rank[a] < key2rank[b]
	end)
	local idx = 1
	for _, key in ipairs(keys) do
		if idx > #mb or key2rank[key] < key2rank[mb[idx]] then
			return key
		end
		idx = idx + 1
	end
	return nil
end

local which_find = function(bookmarks)
	local cands = {}
	for _, item in pairs(bookmarks) do
		if not item.key or item.key == "" then
			item.key = generate_key(bookmarks)
		end
		if #item.tag ~= 0 then
			table.insert(cands, { desc = item.tag, on = item.key, path = item.path })
		end
	end
	sort_bookmarks(cands, "on", "desc", false)
	if #cands == 0 then
		ya.notify({
			title = "Bookmarks",
			content = "Empty bookmarks",
			timeout = 2,
			level = "info",
		})
		return nil
	end
	local idx = ya.which({ cands = cands })
	if idx == nil then
		return nil
	end
	return cands[idx].path
end

local action_jump = function(bookmarks, path, jump_notify)
	if path == nil then
		return
	end
	local tag = bookmarks[path] and bookmarks[path].tag or path
	if string.sub(path, -1) == path_sep then
		ya.emit("cd", { path, raw = true })
	else
		ya.emit("reveal", { path, no_dummy = not fs.cha(Url(path), false), raw = true })
	end
	if jump_notify then
		ya.notify({
			title = "Bookmarks",
			content = 'Jump to "' .. tag .. '"',
			timeout = 2,
			level = "info",
		})
	end
end

local action_save = function(mb_path, bookmarks, path)
	if path == nil or #path == 0 then
		return
	end

	local path_obj = bookmarks[path]
	-- check tag
	local tag = path_obj and path_obj.tag or path:match(".*[\\/]([^\\/]+)[\\/]?$")
	while true do
		local value, event = ya.input({
			title = "Tag (alias name)",
			value = tag,
			pos = { "top-center", y = 3, w = 40 },
			-- TODO: remove this after next yazi released
			position = { "top-center", y = 3, w = 40 },
		})
		if event ~= 1 then
			return
		end
		tag = value or ""
		if #tag == 0 then
			ya.notify({
				title = "Bookmarks",
				content = "Empty tag",
				timeout = 2,
				level = "info",
			})
		else
			-- check the tag
			local tag_obj = nil
			for _, item in pairs(bookmarks) do
				if item.tag == tag then
					tag_obj = item
					break
				end
			end
			if tag_obj == nil or tag_obj.path == path then
				break
			end
			ya.notify({
				title = "Bookmarks",
				content = "Duplicated tag",
				timeout = 2,
				level = "info",
			})
		end
	end
	-- check key
	local key = path_obj and path_obj.key or generate_key(bookmarks)
	while true do
		local value, event = ya.input({
			title = "Key (1 character, optional)",
			value = key,
			pos = { "top-center", y = 3, w = 40 },
			-- TODO: remove this after next yazi released
			position = { "top-center", y = 3, w = 40 },
		})
		if event ~= 1 then
			return
		end
		if not value or value == "" then
			break
		elseif #key == 1 then
			key = value
			-- check the key
			local key_obj = nil
			for _, item in pairs(bookmarks) do
				if item.key == key then
					key_obj = item
					break
				end
			end
			if key_obj == nil or key_obj.path == path then
				break
			else
				ya.notify({
					title = "Bookmarks",
					content = "Duplicated key",
					timeout = 2,
					level = "info",
				})
			end
		else
			ya.notify({
				title = "Bookmarks",
				content = "The length of key shoule be 1",
				timeout = 2,
				level = "info",
			})
		end
	end
	-- save
	set_bookmarks(path, { tag = tag, path = path, key = key })
	bookmarks = get_state_attr("bookmarks")
	save_to_file(mb_path, bookmarks)
	ya.notify({
		title = "Bookmarks",
		content = '"' .. tag .. '" saved"',
		timeout = 2,
		level = "info",
	})
end

local action_delete = function(mb_path, bookmarks, path)
	if path == nil or bookmarks[path] == nil then
		return
	end
	local tag = bookmarks[path].tag
	set_bookmarks(path, nil)
	bookmarks = get_state_attr("bookmarks")
	save_to_file(mb_path, bookmarks)
	ya.notify({
		title = "Bookmarks",
		content = '"' .. tag .. '" deleted',
		timeout = 2,
		level = "info",
	})
end

local action_delete_all = function(mb_path)
	local value, event = ya.input({
		title = "Delete all bookmarks? (y/n)",
		pos = { "top-center", y = 3, w = 40 },
		-- TODO: remove this after next yazi released
		position = { "top-center", y = 3, w = 40 },
	})
	if event ~= 1 then
		return
	end
	if value and string.lower(value) == "y" then
		set_state_attr("bookmarks", {})
		save_to_file(mb_path, {})
		ya.notify({
			title = "Bookmarks",
			content = "All bookmarks deleted",
			timeout = 2,
			level = "info",
		})
	else
		ya.notify({
			title = "Bookmarks",
			content = "Cancel delete",
			timeout = 2,
			level = "info",
		})
	end
end

return {
	setup = function(state, options)
		state.path = options.path
			or (ya.target_family() == "windows" and os.getenv("APPDATA") .. "\\yazi\\config\\bookmark")
			or (os.getenv("HOME") .. "/.config/yazi/bookmark")
		state.cli = options.cli or "fzf"
		state.jump_notify = options.jump_notify and true
		state.readonly = options.readonly and true or false
		state.invalid_lines = {}
		-- init the keys
		local keys = options.keys or "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
		state.keys = {}
		state.key2rank = {}
		for i = 1, #keys do
			local char = keys:sub(i, i)
			table.insert(state.keys, char)
			state.key2rank[char] = i
		end

		-- init the bookmarks
		local bookmarks = {}
		if state.readonly then
			local msgs = {}
			local seen_paths = {}
			local seen_keys = {}
			local items = options.bookmarks or {}
			if type(items) == "table" and #items == 0 and next(items) ~= nil then
				table.insert(msgs, "bookmarks must be a list: { { tag = ..., path = ..., key = ... }, ... }")
			end
			for idx, item in ipairs(items) do
				if type(item) ~= "table" then
					table.insert(msgs, "#" .. idx .. ": not a table")
				else
					local tag, path, key = item.tag, item.path, item.key
					if type(key) == "number" then
						key = tostring(key)
					end
					local ok = true
					if type(tag) ~= "string" or #tag == 0 then
						table.insert(msgs, "#" .. idx .. ": missing tag")
						ok = false
					end
					if type(path) ~= "string" or #path == 0 then
						table.insert(msgs, "#" .. idx .. ": missing path")
						ok = false
					end
					if key ~= nil and (type(key) ~= "string" or (key ~= "" and utf8.len(key) ~= 1)) then
						table.insert(msgs, "#" .. idx .. ": invalid key '" .. tostring(key) .. "'")
						ok = false
					end
					if ok then
						if key and key ~= "" and seen_keys[key] then
							table.insert(msgs, "#" .. idx .. ": duplicate key '" .. key .. "'")
							ok = false
						end
						if seen_paths[path] then
							table.insert(msgs, "#" .. idx .. ": duplicate path '" .. path .. "'")
							ok = false
						end
					end
					if ok then
						if key and key ~= "" then
							seen_keys[key] = true
						end
						seen_paths[path] = true
						bookmarks[path] = { tag = tag, path = path, key = key or "" }
						if key and key ~= "" and not state.key2rank[key] then
							state.key2rank[key] = #state.keys + 1
							state.keys[#state.keys + 1] = key
						end
					end
				end
			end
			if #msgs > 0 then
				ya.notify({
					title = "Bookmarks",
					content = "Invalid bookmarks in config: " .. table.concat(msgs, "; "),
					timeout = 5,
					level = "warn",
				})
			end
			state.bookmarks = bookmarks
			return
		end

		local option_paths = {}
		for _, item in pairs(options.bookmarks or {}) do
			bookmarks[item.path] = { tag = item.tag, path = item.path, key = item.key or "" }
			option_paths[item.path] = true
			if item.key and item.key ~= "" and not state.key2rank[item.key] then
				state.key2rank[item.key] = #state.keys + 1
				state.keys[#state.keys + 1] = item.key
			end
		end
		-- load the config
		local file_existed = false
		local file_paths = {}
		local invalid_lines = {}
		local file = io.open(state.path, "r")
		if file ~= nil then
			file_existed = true
			local lineno = 0
			for line in file:lines() do
				lineno = lineno + 1
				local tag, path, key, invalid = parse_line(line)
				if tag ~= nil then
					key = key or ""
					bookmarks[path] = { tag = tag, path = path, key = key }
					file_paths[path] = true
				elseif invalid then
					table.insert(invalid_lines, lineno)
				end
			end
			file:close()
		end
		local has_new_option = false
		for path in pairs(option_paths) do
			if not file_paths[path] then
				has_new_option = true
				break
			end
		end
		-- create bookmarks file to enable fzf, but never drop lines we cannot parse
		if not file_existed or (has_new_option and #invalid_lines == 0) then
			save_to_file(state.path, bookmarks)
		end
		if #invalid_lines > 0 then
			ya.notify({
				title = "Bookmarks",
				content = "Ignored invalid lines in "
					.. state.path
					.. ": "
					.. table.concat(invalid_lines, ", ")
					.. ". The file will not be changed until these lines are fixed",
				timeout = 5,
				level = "warn",
			})
		end
		state.invalid_lines = invalid_lines
		state.bookmarks = bookmarks
	end,
	entry = function(self, jobs)
		local action = jobs.args[1]
		if not action then
			return
		end
		local readonly = get_state_attr("readonly")
		local write_action = action == "save"
			or action == "rename_by_key"
			or action == "rename_by_fzf"
			or action == "delete_by_key"
			or action == "delete_by_fzf"
			or action == "delete_all"
		if readonly and write_action then
			ya.notify({
				title = "Bookmarks",
				content = "Bookmarks are read-only: edit them in your config",
				timeout = 3,
				level = "warn",
			})
			return
		end
		if not readonly and write_action then
			local invalid_lines = get_state_attr("invalid_lines")
			if invalid_lines and #invalid_lines > 0 then
				ya.notify({
					title = "Bookmarks",
					content = "Not saved: fix the invalid lines in "
						.. get_state_attr("path")
						.. " (lines: "
						.. table.concat(invalid_lines, ", ")
						.. ") and restart Yazi",
					timeout = 5,
					level = "warn",
				})
				return
			end
		end
		local mb_path, cli, bookmarks, jump_notify =
			get_state_attr("path"), get_state_attr("cli"), get_state_attr("bookmarks"), get_state_attr("jump_notify")
		if action == "save" then
			action_save(mb_path, bookmarks, get_hovered_path())
		elseif action == "delete_by_key" then
			action_delete(mb_path, bookmarks, which_find(bookmarks))
		elseif action == "delete_by_fzf" then
			action_delete(mb_path, bookmarks, fzf_find(cli, mb_path, bookmarks, readonly))
		elseif action == "delete_all" then
			action_delete_all(mb_path)
		elseif action == "jump_by_key" then
			action_jump(bookmarks, which_find(bookmarks), jump_notify)
		elseif action == "jump_by_fzf" then
			action_jump(bookmarks, fzf_find(cli, mb_path, bookmarks, readonly), jump_notify)
		elseif action == "rename_by_key" then
			action_save(mb_path, bookmarks, which_find(bookmarks))
		elseif action == "rename_by_fzf" then
			action_save(mb_path, bookmarks, fzf_find(cli, mb_path, bookmarks, readonly))
		end
	end,
}
