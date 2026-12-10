-- Hyprland Lua config
-- Migrated from hyprland.conf

local mainMod    = "SUPER"
local terminal   = "kitty"
local fileManager = "yazi"
local menu       = "fuzzel --no-mouse"


--------------------
---- MONITOR    ----
--------------------

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})


--------------------
---- AUTOSTART  ----
--------------------

hl.on("hyprland.start", function()
    hl.exec_cmd("powerprofilesctl set power-saver")
    -- Синхронная блокировка перед сном (swayidle -w); hypridle и sleep-lock стартуют через graphical-session.target, start здесь — подстраховка
    hl.exec_cmd("bash -c 'systemctl --user import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP && systemctl --user start sleep-lock.service'")
    hl.exec_cmd("hyprlock")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("bash -c 'hyprpaper-download-random'")
    hl.exec_cmd("waybar")
    hl.exec_cmd("bash -c 'pgrep -f \"[/]app-icons watch\" >/dev/null || app-icons watch'")
    hl.exec_cmd("mako")
    hl.exec_cmd("systemctl --user start hyprpolkitagent.service")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    hl.exec_cmd("hyprsunset -t 4500")
    hl.exec_cmd("udiskie --tray")
    hl.exec_cmd("bash -c 'test -p \"$XDG_RUNTIME_DIR/wob.sock\" || mkfifo \"$XDG_RUNTIME_DIR/wob.sock\"; tail -f \"$XDG_RUNTIME_DIR/wob.sock\" | wob'")
end)


------------------------------
---- ENVIRONMENT VARIABLES ----
------------------------------

hl.env("GDK_SCALE",    "2")
hl.env("XCURSOR_SIZE", "32")


-----------------------
---- LOOK AND FEEL ----
-----------------------

hl.config({
    general = {
        gaps_in  = 5,
        gaps_out = 10,
        border_size = 2,
        col = {
            active_border   = { colors = {"rgba(7aa2f7ee)", "rgba(9d7cd8ee)"}, angle = 45 },
            inactive_border = "rgba(24283baa)",
        },
        layout           = "dwindle",
        resize_on_border = true,
    },

    dwindle = {
        preserve_split = true,
    },

    decoration = {
        rounding         = 10,
        active_opacity   = 1.0,
        inactive_opacity = 0.93,
        blur = {
            enabled           = true,
            size              = 6,
            passes            = 2,
            new_optimizations = true,
            xray              = false,
        },
        shadow = {
            enabled      = true,
            range        = 15,
            render_power = 3,
            color        = "rgba(1a1b2699)",
        },
    },

    animations = {
        enabled = true,
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        animate_manual_resizes  = true,
    },

    xwayland = {
        force_zero_scaling = true,
    },
})

hl.config({
    input = {
        kb_layout  = "us,ru",
        kb_options = "grp:lalt_lshift_toggle",
        follow_mouse = 1,
        sensitivity  = 0,
        touchpad = {
            natural_scroll       = true,
            disable_while_typing = true,
        },
    },
})


--------------------
---- GESTURES   ----
--------------------

-- 3-finger horizontal swipe: switch workspaces
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- 3-finger swipe up: toggle app launcher
hl.gesture({ fingers = 3, direction = "up", action = function()
    hl.exec_cmd("bash -c 'pgrep -x fuzzel && pkill fuzzel || fuzzel --no-mouse'")
end })


--------------------
---- ANIMATIONS ----
--------------------

hl.curve("ease",      { type = "bezier", points = { {0.25, 0.46}, {0.45, 0.94} } })
hl.curve("overshoot", { type = "bezier", points = { {0.05, 0.9},  {0.1, 1.05}  } })

hl.animation({ leaf = "windows",     enabled = true, speed = 4, bezier = "overshoot", style = "slide" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 3, bezier = "ease",      style = "popin 80%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3, bezier = "ease" })
hl.animation({ leaf = "border",      enabled = true, speed = 7, bezier = "default" })
hl.animation({ leaf = "fade",        enabled = true, speed = 3, bezier = "ease" })
hl.animation({ leaf = "workspaces",  enabled = true, speed = 3, bezier = "ease", style = "slide" })


--------------------
---- WINDOW RULES --
--------------------

hl.window_rule({
    name  = "float-tui-apps",
    match = { class = "^(impala|bluetui|wiremix)$" },
    float  = true,
    center = true,
    size   = "875 600",
})

hl.window_rule({
    name  = "float-tui-popup",
    match = { title = "^(power-menu|tui-popup-.*)$" },
    float  = true,
    center = true,
})

hl.layer_rule({
    name    = "screenshot-freeze-no-anim",
    match   = { namespace = "^screenshot-freeze$" },
    no_anim = true,
    blur    = false,
})

-- Close any TUI popup window when clicking outside its bounds
do
    local popup_addr = nil
    local close_stamp_file = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hypr-tui-popup-closed"

    local function is_tui_popup(win)
        if not win then
            return false
        end
        local title = win.title or ""
        local init_title = win.initial_title or ""
        return title == "power-menu"
            or init_title == "power-menu"
            or title:match("^tui%-popup%-") ~= nil
            or init_title:match("^tui%-popup%-") ~= nil
    end

    hl.on("window.open", function(win)
        if is_tui_popup(win) then
            popup_addr = win.address
        end
    end)

    local function clear_popup(win)
        if win and win.address == popup_addr then
            popup_addr = nil
        end
    end
    hl.on("window.close", clear_popup)
    hl.on("window.destroy", clear_popup)

    local function close_on_outside_click()
        if not popup_addr then
            return
        end
        local win = hl.get_window("address:" .. popup_addr)
        if not win or not is_tui_popup(win) then
            popup_addr = nil
            return
        end
        local pos = hl.get_cursor_pos()
        if not pos or not win.at or not win.size then
            return
        end
        local wx = win.at.x or win.at[1]
        local wy = win.at.y or win.at[2]
        local ww = win.size.x or win.size.w or win.size[1]
        local wh = win.size.y or win.size.h or win.size[2]
        if not (wx and wy and ww and wh) then
            return
        end
        if pos.x < wx or pos.x > wx + ww or pos.y < wy or pos.y > wy + wh then
            if io and io.open then
                local f = io.open(close_stamp_file, "w")
                if f then
                    f:write("1")
                    f:close()
                end
            end
            hl.dispatch(hl.dsp.window.close({ window = "address:" .. win.address }))
        end
    end

    hl.bind("mouse:272", close_on_outside_click, { mouse = true, non_consuming = true, ignore_mods = true })
    hl.bind("mouse:273", close_on_outside_click, { mouse = true, non_consuming = true, ignore_mods = true })
end

---------------------
---- KEYBINDINGS ----
---------------------

-- Terminal
hl.bind("SUPER + Return", hl.dsp.exec_cmd(terminal))
hl.bind("SUPER + T",      hl.dsp.exec_cmd(terminal))
hl.bind("CTRL + ALT + T", hl.dsp.exec_cmd(terminal))

-- Window management
hl.bind("SUPER + Q",          hl.dsp.window.close())
hl.bind("SUPER + SHIFT + M",  hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind("SUPER + E",          hl.dsp.exec_cmd(terminal .. " " .. fileManager))
hl.bind("SUPER + V",          hl.dsp.exec_cmd("~/.config/waybar/launch_tui_popup.sh clipboard 78c 22c ~/.config/waybar/clipboard_menu.py"))
hl.bind("SUPER + SHIFT + V",  hl.dsp.window.float({ action = "toggle" }))
hl.bind("SUPER + F",          hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind("SUPER + SHIFT + F",  hl.dsp.window.fullscreen())
hl.bind("SUPER + P",          hl.dsp.window.pseudo())
hl.bind("SUPER + S",          hl.dsp.layout("togglesplit"))
hl.bind("SUPER + SPACE",      hl.dsp.exec_cmd(menu))
hl.bind("SUPER + ALT + L",    hl.dsp.exec_cmd("bash ~/.config/hypr/hyprlock-start.sh"))

-- Focus (arrows & vim keys)
hl.bind("SUPER + left",  hl.dsp.focus({ direction = "left" }))
hl.bind("SUPER + right", hl.dsp.focus({ direction = "right" }))
hl.bind("SUPER + up",    hl.dsp.focus({ direction = "up" }))
hl.bind("SUPER + down",  hl.dsp.focus({ direction = "down" }))
hl.bind("SUPER + H",     hl.dsp.focus({ direction = "left" }))
hl.bind("SUPER + L",     hl.dsp.focus({ direction = "right" }))
hl.bind("SUPER + K",     hl.dsp.focus({ direction = "up" }))
hl.bind("SUPER + J",     hl.dsp.focus({ direction = "down" }))

-- Move windows
hl.bind("SUPER + CTRL + left",  hl.dsp.window.move({ direction = "left" }))
hl.bind("SUPER + CTRL + right", hl.dsp.window.move({ direction = "right" }))
hl.bind("SUPER + CTRL + up",    hl.dsp.window.move({ direction = "up" }))
hl.bind("SUPER + CTRL + down",  hl.dsp.window.move({ direction = "down" }))
hl.bind("SUPER + CTRL + H",     hl.dsp.window.move({ direction = "left" }))
hl.bind("SUPER + CTRL + L",     hl.dsp.window.move({ direction = "right" }))
hl.bind("SUPER + CTRL + K",     hl.dsp.window.move({ direction = "up" }))
hl.bind("SUPER + CTRL + J",     hl.dsp.window.move({ direction = "down" }))

-- Mouse workspace scroll & drag/resize
hl.bind("SUPER + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind("SUPER + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))
hl.bind("SUPER + mouse:272",  hl.dsp.window.drag(),   { mouse = true })
hl.bind("SUPER + mouse:273",  hl.dsp.window.resize(), { mouse = true })

-- Workspace navigation
hl.bind("SUPER + Tab",            hl.dsp.focus({ workspace = "e+1" }))
hl.bind("SUPER + comma",          hl.dsp.focus({ workspace = "e-1" }))
hl.bind("SUPER + period",         hl.dsp.focus({ workspace = "e+1" }))
hl.bind("SUPER + Page_Down",      hl.dsp.focus({ workspace = "e+1" }))
hl.bind("SUPER + Page_Up",        hl.dsp.focus({ workspace = "e-1" }))
hl.bind("SUPER + CTRL + Page_Down", hl.dsp.window.move({ workspace = "e+1" }))
hl.bind("SUPER + CTRL + Page_Up",   hl.dsp.window.move({ workspace = "e-1" }))

for i = 1, 10 do
    local key = i % 10
    hl.bind("SUPER + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Screenshots
hl.bind("Print",             hl.dsp.exec_cmd("bash ~/.config/hypr/screenshot-area.sh"))
hl.bind("SHIFT + Print",     hl.dsp.exec_cmd("bash ~/.config/hypr/screenshot-area.sh"))
hl.bind("CTRL + Print",      hl.dsp.exec_cmd("grim - | wl-copy"))
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("bash ~/.config/hypr/screenshot-area.sh"))

-- Screen recording
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd("record-screen area"))
hl.bind("SUPER + ALT + R",   hl.dsp.exec_cmd("record-screen screen"))

-- Audio — volume with wob progress bar
local wob_vol_up   = "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+ && wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{printf \"%d\\n\", $2 * 100}' > $XDG_RUNTIME_DIR/wob.sock"
local wob_vol_down = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- && wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{printf \"%d\\n\", $2 * 100}' > $XDG_RUNTIME_DIR/wob.sock"

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(wob_vol_up),                                       { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(wob_vol_down),                                     { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true })

-- Brightness with wob progress bar
local wob_bright_up   = "brightnessctl set 5%+ && echo $(( $(brightnessctl get) * 100 / $(brightnessctl max) )) > $XDG_RUNTIME_DIR/wob.sock"
local wob_bright_down = "brightnessctl set 5%- && echo $(( $(brightnessctl get) * 100 / $(brightnessctl max) )) > $XDG_RUNTIME_DIR/wob.sock"

hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd(wob_bright_up),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(wob_bright_down), { locked = true, repeating = true })

-- Media keys
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"),   { locked = true })
