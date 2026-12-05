-- Use DF-style zero-based vectors for bar and passage references.
local function vector(list)
    local methods={}
    function methods:insert(i,value) table.insert(list,i=='#' and #list+1 or i+1,value) end
    function methods:erase(i) table.remove(list,i+1) end
    return setmetatable({}, {__len=function() return #list end,
        __index=function(_,i) return type(i)=='number' and list[i+1] or methods[i] end,
        __ipairs=function() return function(_,i)i=i+1;if list[i+1]~=nil then return i,list[i+1] end end,nil,-1 end})
end
local style={}
for i,v in ipairs{'FreeTempo','VerySlow','Slow','WalkingPace','ModeratelyPaced','ModeratelyFast','Fast','VeryFast','ExtremelyFast'} do
    style[i]=v;style[v]=i
end
local culture={performed_rhythm_id=vector{9}}
local pattern={name='zut',bars=vector{{length=3},{length=4}}}
local r={patterns=vector{pattern},sub_rhythms=vector{{name='var'}}}
local env=setmetatable({df={musical_form_style=style,musical_form_passage_type={[0]='Theme'},
    musical_form_purpose={[0]='Entertainment',[1]='Military',[2]='Devotion',Entertainment=0,Military=1,Devotion=2},
    rhythm={find=function(id) if id==9 then return r end end},
    historical_entity={find=function(id) if id==4 then return culture end end}},dfhack={df2utf=function(s)return s end}},
    {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/music_score.lua','t',env))()
local score={rhythm_id=-1,sub_rhythm=-1,rhythm_pattern=-1,tempo_style=-1,originating_entity=4,
    purpose=0,devotion_target=-1,
    features={},instruments=vector{{}},passages=vector{{type=0,rhythm_id=-1,sub_rhythm=-1,rhythm_pattern=-1}},
    play_order=vector{{passage_index=vector{0,0,0},passage_num=1,min_number=1,max_number=2}}}
local choices=env.settings('musical',score)
assert(#choices[1].options==10 and choices[1].options[10].value==style.ExtremelyFast)
assert(choices[2].key=='rhythm' and choices[2].options[2].label=='zut (3+4 beats)')
assert(not env.apply('musical',score,{tempo=style.Fast,rhythm='11/-1/0'}) and score.tempo_style==-1)
assert(not env.apply('musical',score,{purpose=2,tempo=style.Fast}) and score.purpose==0 and score.tempo_style==-1)
assert(env.apply('musical',score,{rhythm='9/0/-1',tempo=style.Fast,syncopation=1,
    purpose=1,['tempo/0']=style.WalkingPace,['repeats/0']=2}))
assert(score.rhythm_id==9 and score.sub_rhythm==0 and score.rhythm_pattern==-1 and score.features.Syncopate)
assert(score.purpose==1)
assert(score.passages[0].tempo_style==style.WalkingPace and score.play_order[0].min_number==2 and score.play_order[0].max_number==2)
assert(env.apply('musical',score,{rhythm='9/-1/0'}))
local info=table.concat(env.describe('musical',score),'\n')
assert(info:find('zut (3+4 beats)',1,true) and info:find('2 to 2 times',1,true))
local first=score.play_order[0]
local second={passage_index=vector{0,0,0},passage_num=1,min_number=1,max_number=1}
local third={passage_index=vector{0,0,0},passage_num=1,min_number=2,max_number=3}
score.play_order:insert('#',second)
score.play_order:insert('#',third)
assert(not env.apply('musical',score,{playback_order={1,1,0},tempo=style.Fast}))
assert(not env.apply('musical',score,{playback_order={2,1},tempo=style.Fast}))
assert(score.play_order[0]==first and score.play_order[1]==second and score.play_order[2]==third)
assert(env.apply('musical',score,{playback_order={2,0,1},['repeats/1']=3,['rhythm/0']='9/0/-1'}))
assert(score.play_order[0]==third and score.play_order[1]==first and score.play_order[2]==second)
assert(second.min_number==3 and second.max_number==3 and first.min_number==2)
assert(score.passages[0].rhythm_id==9 and score.passages[0].sub_rhythm==0 and score.sub_rhythm==-1)
assert(env.apply('musical',score,{first_group=2}))
assert(score.play_order[0]==second and score.play_order[1]==third and score.play_order[2]==first)
print('Native rhythm references, bar counts, passage tempo, repetitions, and playback order passed.')
