hl.config({
    animations = {
        enabled = true,
    },
})

-- Snappy animation curves
hl.curve("specialWorkSwitch", { type = "bezier", points = { { 0.05, 0.85 }, { 0.1, 1 } } })
hl.curve("emphasizedAccel", { type = "bezier", points = { { 0.2, 0 }, { 0.8, 0.4 } } })
hl.curve("emphasizedDecel", { type = "bezier", points = { { 0.05, 0.85 }, { 0.1, 1 } } })
hl.curve("standard", { type = "bezier", points = { { 0.12, 0.8 }, { 0.1, 1 } } })

-- Snappy animation configs
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.2, bezier = "emphasizedDecel", style = "slide" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.6, bezier = "emphasizedAccel", style = "slide" })
hl.animation({ leaf = "fadeLayers", enabled = true, speed = 2.0, bezier = "standard" })

hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.6, bezier = "emphasizedDecel" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.8, bezier = "emphasizedAccel" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.8, bezier = "standard" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.6, bezier = "standard" })

hl.animation({
    leaf    = "specialWorkspace",
    enabled = true,
    speed   = 2.4,
    bezier  = "specialWorkSwitch",
    style   = "slidefadevert 15%"
})
hl.animation({ leaf = "fade", enabled = true, speed = 2.4, bezier = "standard" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 2.4, bezier = "standard" })
hl.animation({ leaf = "border", enabled = true, speed = 2.8, bezier = "standard" })
