-- xrRazom 1.5 DX11: phase_combine writes rt_Color ($user$albedo).
-- The MSAA renderer uses a separate C++ blender. Keep both standard
-- postprocess variants here, including GAMMA's colour grading.
local function bind_scene(shader, pixel)
    shader:begin("stub_notransform_postpr", pixel)
    shader:fog(false)
    shader:zb(false, false)
    shader:dx10texture("s_base0", "$user$albedo")
    shader:dx10texture("s_base1", "$user$albedo")
    shader:dx10texture("s_noise", "fx\\fx_noise2")
    shader:dx10sampler("smp_rtlinear")
    shader:dx10sampler("smp_linear")
end

function normal(shader)
    bind_scene(shader, "postprocess")
end

function l_special(shader)
    bind_scene(shader, "postprocess_CM")
    shader:dx10texture("s_grad0", "$user$cmap0")
    shader:dx10texture("s_grad1", "$user$cmap1")
end
