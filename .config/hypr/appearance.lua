-- =============================================================================
-- appearance.lua — borders, gaps, animations, blur, decorations, input
--
-- Key mapping note: Hyprland's internal option names use ':' separators
-- (general:gaps_in, group:col.border_active). The Lua layer converts ':' to
-- '.' and '-' to '_', then hl.config walks nested tables joining with '.'.
--
-- Host-specific input (touchpad, gestures, monitors) lives in hosts/*.lua.
-- Window transparency: base values below are overridden by transparency.lua
-- (required right after this file), which applies the persisted mode.
-- =============================================================================

local C = require("palette")

hl.config({
    general = {
        gaps_in         = 4,
        gaps_out        = 5,        -- = QuickShell Config.edge (bar, panels, popups)
        gaps_workspaces = 5,

        border_size = 0,

        resize_on_border = false,
        no_focus_fallback = true,

        snap = {
            enabled      = true,
            window_gap   = 4,
            monitor_gap  = 5,
            respect_gaps = true,
        },

        allow_tearing = false,
        layout        = "dwindle",
    },

    decoration = {
        -- = QuickShell Config.radiusPanel: windows and shell panels share corners
        rounding = 12,

        active_opacity     = 1.0,
        inactive_opacity   = 1.0,
        fullscreen_opacity = 1.0,

        blur = {
            enabled           = false,
            size              = 3,
            -- Was 4. The blur preset in transparency.lua sets 2; 4 passes at
            -- 2560x1600 is a lot of fill rate for no visible gain over 2.
            passes            = 2,
            new_optimizations = true,
            ignore_opacity    = true,
            -- xray skips blurring behind windows: cheaper AND avoids the
            -- smeared look when stacking.
            xray              = true,
        },

        shadow = {
            enabled      = true,
            -- Was range 16 / power 3. Shadow cost scales with range; 12/2 is
            -- visually near-identical at rounding 10 and cheaper per frame.
            range        = 12,
            render_power = 2,
            color        = "rgba(0000004a)",
        },
    },

    animations = {
        enabled = true,
    },

    dwindle = {
        preserve_split  = true,
        smart_split     = false,
        smart_resizing  = false,
    },

    misc = {
        disable_hyprland_logo      = true,
        disable_splash_rendering   = true,
        -- Shown before the wallpaper daemon paints (login -> desktop). Theme
        -- bg instead of the default near-black shortens the visible blackout.
        background_color           = C.bg,
        -- VRR only for fullscreen apps (games, video). Always-on VRR made
        -- animation frame pacing uneven: workspace swipes stuttered at
        -- 50-80 FPS on the 240 Hz panel, smooth with VRR off (tested 2026-12-15).
        vrr                        = 2,
        mouse_move_enables_dpms    = true,
        key_press_enables_dpms     = true,
        animate_manual_resizes     = false,
        animate_mouse_windowdragging = false,
        enable_swallow             = false,
        allow_session_lock_restore = true,
        focus_on_activate          = true,
    },

    input = {
        kb_layout          = "us",
        numlock_by_default = true,
        repeat_delay       = 250,
        repeat_rate        = 35,

        follow_mouse = 1,
    },

    binds = {
        scroll_event_delay = 0,
    },

    group = {
        col = {
            border_active   = C.accent,
            border_inactive = "rgba(00000040)",
        },

        groupbar = {
            enabled     = true,
            height      = 14,
            font_family = "JetBrainsMono Nerd Font",
            font_size   = 9,
            text_color  = C.fg,
            col = {
                active   = C.accent,
                inactive = C.surface2,
            },
        },
    },

    xwayland = {
        force_zero_scaling = true,
    },
})

-- =============================================================================
-- ANIMATION CURVES
--
-- `speed` is DURATION IN DECISECONDS. speed = 2 means 200ms. Higher is
-- SLOWER, not faster — this is the single most common thing people get
-- backwards when tuning. For spring curves the physics determine the shape and
-- speed scales the resulting duration.
--
-- Spring damping ratio  z = dampening / (2 * sqrt(stiffness * mass))
--   z < 1  underdamped, overshoots and settles back
--   z = 1  critically damped, fastest approach with zero overshoot
-- No overshoot anywhere (same rule as the QuickShell panels).
-- =============================================================================

-- z = 49 / (2*sqrt(600)) ~= 1.00 — critically damped: fastest approach with
-- zero overshoot. Window open and tiling rearrange.
hl.curve("crisp",  { type = "spring", mass = 1, stiffness = 600, dampening = 49 })

-- One bezier family, shared with QuickShell (globals/Config.qml curveStd /
-- curveExit), so windows and the shell move alike. No overshoot.
--   std   enter / move: very fast start, long soft settle (the former
--         "expo": a gesture swipe released mid-way continues at finger speed
--         instead of hitching; a slower start read as abrupt)
--   exit  dismiss: accelerates away
hl.curve("std",  { type = "bezier", points = { { 0.16, 1 }, { 0.3, 1 } } })
hl.curve("exit", { type = "bezier", points = { { 0.3, 0 },  { 0.8, 0.15 } } })
-- Hyprland default config's workspace curve: even pace, soft end.
hl.curve("almostLinear", { type = "bezier", points = { { 0.5, 0.5 }, { 0.75, 1 } } })

-- =============================================================================
-- ANIMATIONS
--
-- Principle throughout: OUT is faster than IN. Dismissing something should
-- feel instant because you have already decided; appearing can afford shape.
-- The old config used one duration for both, which is the main reason closing
-- windows felt sluggish.
--
-- `popin N%` is the START scale. The old 60% meant windows grew from
-- nearly two-thirds size — a large, slow-reading movement. 88-92% is a
-- subtle pop that reads as immediate.
-- =============================================================================

-- Low Power runs every animation faster (power.lua animScale, 0.7).
local ANIM = require("power").animScale()

-- Windows: spring in, exit curve out.
hl.animation({ leaf = "windowsIn",   enabled = true, speed = 2.4 * ANIM, spring = "crisp",  style = "popin 88%" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 1.4 * ANIM, bezier = "exit",   style = "popin 92%" })
-- Tiling rearrange when a window opens/closes/moves. Critically damped so
-- neighbouring windows do not wobble into place.
hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.0 * ANIM, spring = "crisp" })

-- Fades. Split in/out; both well under the ~200ms perceptual "instant" line.
hl.animation({ leaf = "fadeIn",  enabled = true, speed = 1.5 * ANIM, bezier = "std" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.1 * ANIM, bezier = "exit" })

-- Layer surfaces. QuickShell animates its own (namespaces qs-*: no_anim in
-- rules.lua); these apply to every other layer (overview, portals, ...).
hl.animation({ leaf = "layersIn",      enabled = true, speed = 2.2 * ANIM, bezier = "std",  style = "popin 90%" })
hl.animation({ leaf = "layersOut",     enabled = true, speed = 1.4 * ANIM, bezier = "exit", style = "popin 93%" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true, speed = 1.5 * ANIM, bezier = "std" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.1 * ANIM, bezier = "exit" })

-- Workspace switching: Hyprland's default curve (near-linear). A swipe
-- released mid-way finishes at an even pace instead of a fast-start snap.
-- slidefade: windows fade out / in as they slide.
hl.animation({ leaf = "workspaces", enabled = true, speed = 1.94 * ANIM, bezier = "almostLinear", style = "slidefade" })
-- Scratchpads (special workspaces: dropdown, tmux, AI, music): a short
-- slide + fade instead of a full-height slide. 20% of the travel moves far
-- fewer pixels (large blurred windows re-blur every frame of a slide) and
-- never has the jump-then-crawl of a long front-loaded curve.
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 2.2 * ANIM, bezier = "std",  style = "slidefadevert 20%" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 1.4 * ANIM, bezier = "exit", style = "slidefadevert 20%" })

-- border_size = 0, so border and borderangle animate nothing. borderangle in
-- particular is a continuous loop when enabled. Explicitly off.
hl.animation({ leaf = "border",      enabled = false })
hl.animation({ leaf = "borderangle", enabled = false })
