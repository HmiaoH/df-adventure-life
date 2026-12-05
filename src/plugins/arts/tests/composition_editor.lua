-- Retain the bottom form when the editor submits unchanged native controls.
local env=setmetatable({
    reqscript=function() return {} end,
    require=function() return {} end,
    defclass=function() return {ATTRS=function() end} end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/composition_editor.lua','t',env))()
assert(env.normalized_order({0,1,2})==nil)
local changed={1,2,0}
assert(env.normalized_order(changed)==changed)
assert(env.choice_value({current_value=0},0)==nil)
assert(env.choice_value({current_value=0},'native')==nil)
assert(env.choice_value({current_value=0},1)==1)
assert(env.choice_value({current_value=1},0)==0)
assert(env.section_change('musical',1,{tempo=6,['tempo/1']=7})==nil)
assert(env.section_change('musical',1,{['tempo/0']=0})=='tempo/0')
assert(env.section_change('musical',1,{['tempo/0']='native',['rhythm/0']=2})=='rhythm/0')
assert(env.section_change('poetic',1,{part_1_line_1_meter_length=4,part_10_count=3})=='part_1_line_1_meter_length')
assert(env.section_change('dance',1,{section_1_move_1_modifier=2})=='section_1_move_1_modifier')
print('Composition picks preserve the original form for unchanged options and group order.')
