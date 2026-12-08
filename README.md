# Yet another bookmarks

A [Yazi](https://github.com/sxyazi/yazi) plugin for bookmark management, supporting the following features

- Persistent bookmarks. No bookmarks are lost after you close yazi.
- Quickly jump, delete, and rename a bookmark by keymap.
- Support fuzzy search through [fzf](https://github.com/junegunn/fzf).
- Configure your bookmarks using Lua language.

## Installation

> [!NOTE]
> Yazi >= 25.6.11

```sh
ya pkg add h-hg/yamb
```

## Usage

Add this to your `init.lua`

```lua
-- You can configure your bookmarks by lua language
local bookmarks = {}

local path_sep = package.config:sub(1, 1)
local home_path = ya.target_family() == "windows" and os.getenv("USERPROFILE") or os.getenv("HOME")
if ya.target_family() == "windows" then
  table.insert(bookmarks, {
    tag = "Scoop Local",
    path = (os.getenv("SCOOP") or home_path .. "\\scoop") .. "\\",
    key = "p"
  })
  table.insert(bookmarks, {
    tag = "Scoop Global",
    path = (os.getenv("SCOOP_GLOBAL") or "C:\\ProgramData\\scoop") .. "\\",
    key = "P"
  })
end
table.insert(bookmarks, {
  tag = "Desktop",
  path = home_path .. path_sep .. "Desktop" .. path_sep,
  key = "d"
})

require("yamb"):setup {
  -- Optional, the path ending with path seperator represents folder.
  bookmarks = bookmarks,
  -- Optional, recieve notification everytime you jump.
  jump_notify = true,
  -- Optional, the cli of fzf.
  cli = "fzf",
  -- Optional, a string used for randomly generating keys, where the preceding characters have higher priority.
  keys = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
  -- Optional, the path of bookmarks
  path = (ya.target_family() == "windows" and os.getenv("APPDATA") .. "\\yazi\\config\\bookmark") or
        (os.getenv("HOME") .. "/.config/yazi/bookmark"),
}
```

Add this to your `keymap.toml`:

```toml
[[mgr.prepend_keymap]]
on = [ "u", "a" ]
run = "plugin yamb -- save"
desc = "Add bookmark"

[[mgr.prepend_keymap]]
on = [ "u", "g" ]
run = "plugin yamb -- jump_by_key"
desc = "Jump bookmark by key"

[[mgr.prepend_keymap]]
on = [ "u", "G" ]
run = "plugin yamb -- jump_by_fzf"
desc = "Jump bookmark by fzf"

[[mgr.prepend_keymap]]
on = [ "u", "d" ]
run = "plugin yamb -- delete_by_key"
desc = "Delete bookmark by key"

[[mgr.prepend_keymap]]
on = [ "u", "D" ]
run = "plugin yamb -- delete_by_fzf"
desc = "Delete bookmark by fzf"

[[mgr.prepend_keymap]]
on = [ "u", "A" ]
run = "plugin yamb -- delete_all"
desc = "Delete all bookmarks"

[[mgr.prepend_keymap]]
on = [ "u", "r" ]
run = "plugin yamb -- rename_by_key"
desc = "Rename bookmark by key"

[[mgr.prepend_keymap]]
on = [ "u", "R" ]
run = "plugin yamb -- rename_by_fzf"
desc = "Rename bookmark by fzf"
```

## Bookmarks file format

Each bookmark is one line as `tag`, `path` and `key`, separated by TABs (a run
of one or more TABs is accepted between fields). CRLF line endings are accepted.
Blank lines and lines whose first non-space character is `#` are ignored. Lines
that do not parse are reported when Yazi starts; while such lines exist the
plugin never writes the file (neither at setup nor on save/rename/delete), so
nothing is lost. Comments are dropped when the plugin itself saves a clean file.

## Read-only bookmarks from config

Keep bookmarks in a Lua file and load them directly. The plugin never reads or
writes its own bookmark file in this mode:

```lua
local home = os.getenv("HOME") or os.getenv("USERPROFILE")
local ok, bookmarks = pcall(dofile, home .. "/.config/yazi/bookmarks.lua")
if not ok then
  bookmarks = {}
end
require("yamb"):setup({ bookmarks = bookmarks, readonly = true, jump_notify = true, cli = "fzf" })
```

The bookmarks file returns a table:

```lua
return {
  { tag = "docs", path = "/home/user/Documents/", key = "d" },
  { tag = "src", path = "/home/user/src/", key = "s" },
}
```

When `readonly = true`:

- Bookmarks come only from `options.bookmarks`; the plugin never reads or writes the bookmark file.
- fzf actions use a temporary file that is removed after use.
- Invalid entries are skipped and reported with a warning.
- Save, rename and delete actions are disabled.
- Keys are one character (a number is accepted).
- Edit the config file and restart Yazi to apply changes.
