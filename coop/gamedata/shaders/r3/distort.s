-- GAMMA SSS 24 names the menu target scene_aa. xrRazom v1.5 render_menu
-- writes the main layer to rt_Generic_0 and the magnifier to rt_Generic_1.
function normal(shader)
    shader:begin("stub_notransform_t", "distort")
    shader:fog(false)
    shader:zb(false, false)
    shader:dx10texture("s_base", "$user$generic0")
    shader:dx10texture("s_distort", "$user$generic1")
    shader:dx10sampler("smp_rtlinear")
end
