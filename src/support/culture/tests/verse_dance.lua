-- Run with Lua 5.3 from the project root.
local function vector(data)
    return setmetatable({},{
        __len=function() return #data end,
        __index=function(_,i) assert(i>=0 and i<#data);return data[i+1] end,
        __newindex=function(_,i,v) assert(i>=0 and i<#data);data[i+1]=v end,
        __ipairs=function(self)
            return function(_,i)
                i=i+1
                if i<#data then return i,data[i+1] end
            end,self,-1
        end,
    })
end

local function part(lo,hi,length,rhymes)
    local result={count_min=lo,count_max=hi,size=length,flags={},some_lines_syllables=0,some_lines_pattern=-1}
    for _,name in ipairs{'line_feet','line_patterns','line_caesura_positions','line_features','additional_features',
        'line_mood','line_subject','line_action','line_persona_ind','line_subject_target'} do result[name]=vector{} end
    result.line_endings=vector(rhymes or {})
    result.refrain_id,result.refrain_line=vector{-1,-1},vector{-1,-1}
    return result
end

local function poetic(stress,tone,parts)
    return {flags={tone_patterns=tone},features={},each_line_feet=0,each_line_pattern=stress,parts=vector(parts)}
end

local function dance(shape,group,lo,hi,param,flags)
    local section={section_grouping=group,section_grouping_number_min=lo,section_grouping_number_max=hi,
        section_group_shape=shape,movement_path=-1,move_id=-1,type=vector{6},modifier=vector{-1},
        parameter=vector{param},location=vector{{whole=flags}},musical_passage_id=2}
    return {group_size=group,group_number_min=lo,group_number_max=hi,configuration=shape,
        movement_path=-1,basic_movement_index=-1,move_type=vector{},move_modifier=vector{},
        move_parameter=vector{},move_location=vector{},sections=vector{section},moves=vector{},musical_form_id=11}
end

local p=poetic(0,false,{part(3,5,5,{0,1,1,0,0})})
local donor=poetic(1,false,{part(1,1,3)})
p.mood,donor.mood=0,1
local wrong_tone=poetic(2,true,{part(1,1,3)})
local linked=poetic(0,false,{part(1,1,3)})
linked.parts[0].refrain_id[0]=0
local d=dance(0,2,3,4,90,0)
local dance_donor=dance(1,2,3,4,180,0)
local wrong_turn_sign=dance(2,2,4,7,-45,0)
local wrong_flags=dance(2,2,4,7,45,1)
local graceful=dance(0,2,3,4,90,0)
graceful.sections[0].modifier[0]=1
d.context,dance_donor.context=0,1
d.movement_path,d.sections[0].movement_path=0,0
dance_donor.movement_path,dance_donor.sections[0].movement_path=1,1
wrong_flags.movement_path=2
local env=setmetatable({df={
    poetic_form_pattern={[0]='BAB',[1]='BAA',[2]='AAA'},
    poetic_form_mood={[0]='Narrative',[1]='Solemn',[2]='Riddle',_last_item=2},
    poetic_form_caesura_position={[1]='Medial'},
    dance_form_context={[0]='Sacred',[1]='Celebration',[2]='Performance',_last_item=2},
    dance_form_move_modifier={[1]='Graceful'},
    dance_form_group_size={[2]='Group',Group=2,Partner=1},
    dance_form_configuration={[0]='Circle',[1]='SingleLine',[2]='DoubleCircle'},
    dance_form_movement_path={[0]='TurnClockwise',[1]='TurnCounterClockwise',[2]='ImprovisedPath'},
    dance_form_move_type={[6]='Turn'},
    global={world={poetic_forms={all=vector{p,donor,wrong_tone,linked}},
        dance_forms={all=vector{d,dance_donor,wrong_turn_sign,wrong_flags,graceful}}}},
}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/verse_dance.lua','t',env))()

local function choices(kind,form)
    local result={}
    for _,group in ipairs(env.settings(kind,form)) do
        assert(group.options[1].value=='native')
        result[group.key]={}
        for _,option in ipairs(group.options) do result[group.key][option.value]=option.label end
    end
    return result
end
local qopts=choices('poetic',p)
assert(qopts.line_meter_pattern[1]=='Pattern BAA' and not qopts.line_meter_pattern[2])
assert(qopts.part_1_count[3] and qopts.part_1_count[5] and not qopts.part_1_size)
assert(qopts.mood[1]=='Solemn')
assert(qopts.mood[2]=='Riddle')
p.every_line_caesura_position=1
assert(table.concat(env.poetic_meter(p),' '):find('Caesura: Medial',1,true))
assert(not choices('poetic',linked).part_1_size)
assert(env.apply('poetic',p,{line_meter_pattern='native',part_1_count='native'}))
assert(p.each_line_pattern==0 and p.parts[0].count_max==5)
assert(not env.apply('poetic',p,{line_meter_pattern=1,part_1_count=7}))
assert(p.each_line_pattern==0 and p.parts[0].count_min==3)
assert(env.apply('poetic',p,{line_meter_pattern=1,part_1_count=5,mood=1}))
assert(p.each_line_pattern==1 and p.parts[0].count_min==5 and p.parts[0].count_max==5)
assert(p.mood==1)
assert(p.parts[0].line_endings[4]==0)

local dopts=choices('dance',d)
assert(dopts.context[2]=='Performance')
assert(dopts.formation[1] and not dopts.formation[2])
assert(dopts.section_1_formation[1] and not dopts.section_1_formation[2])
assert(dopts.path[1] and not dopts.path[2] and dopts.section_1_path[1])
assert(dopts.section_1_step_1[180] and not dopts.section_1_step_1[45] and not dopts.section_1_step_1[-45])
assert(dopts.section_1_step_1_modifier[1]=='Graceful')
assert(not env.apply('dance',d,{section_1_step_1=180,section_1_step_1_modifier=1}))
assert(d.sections[0].parameter[0]==90 and d.sections[0].modifier[0]==-1)
assert(env.apply('dance',d,{formation=1,section_1_path=1,section_1_step_1=180,context=1}))
assert(d.configuration==1 and d.sections[0].parameter[0]==180 and d.sections[0].location[0].whole==0)
assert(d.context==1)
assert(d.movement_path==0 and d.sections[0].movement_path==1)
assert(d.sections[0].musical_passage_id==2 and d.musical_form_id==11)
assert(table.concat(env.describe('dance',d),' '):find('Turn (180 degrees)',1,true))
print('Verse and choreography options preserve rhyme, performer constraints, and accompaniment OK')
