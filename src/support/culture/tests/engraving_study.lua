local at={x=8,y=11,z=4}
local a={pos={x=7,y=11,z=4}}
local record={artist=9,art_id=0,art_subid=0,flags={hidden=false}}
local function title(s)return {has_name=true,s=s}end
local hf={[9]={name=title('Carver')},[21]={name=title('A friend')}}
local art={name=title('Farewell'),elements={{histfig=21},{histfig=21}}}
local book,saves={},0
local mods={fort_jobs={craft_location=function(pos)return pos end,craft_engraving=function()return record end},
    world_sites={local_site=function()return {id=12}end},['resident-contracts']={get_book=function()return book end,
    save=function()saves=saves+1 end}}
local env=setmetatable({reqscript=function(s)return mods[s:match('[^/]+$')] end,
    df={global={cur_year=93,cur_year_tick=62},historical_figure={find=function(i)return hf[i]end},
        art_image_chunk={find=function()return {images=setmetatable({[0]={art_image=art}},{__len=function()return 1 end})}end},
        art_image_element_creaturest={is_instance=function()return true end},job_art_specifier_type={ArtImage=3}},
    dfhack={utf2df=function(s)return s end,df2utf=function(s)return s end,translation={translateName=function(n)return n.s end}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/engraving_study.lua','t',env))()
local function options()
    local rows={}
    env.add_rows(rows,a,at,function(notes)assert(#notes==3 and notes[3].text=='Depicts A friend.')end,function()end)
    return rows
end
local row=options()[1]
record.flags.hidden=true;assert(#options()==0);row.run();assert(saves==0)
record.flags.hidden=false;record.art_subid=1;row.run();assert(saves==0)
record.art_subid=0;row.run();row.run();assert(saves==1)
local subs=env.subjects(book);assert(#subs==1 and subs[1].id==0 and subs[1].subid==0 and subs[1].name=='Farewell')
local cards=env.topics(book,{hist_figure_id=9});assert(#cards==1)
assert(env.discuss(book,{hist_figure_id=9},cards[1].id)[1]:find('my work',1,true))
assert(#env.topics(book,{hist_figure_id=9})==0 and #env.topics(book,{hist_figure_id=21})==1)
assert(env.discuss(book,{hist_figure_id=21},cards[1].id)[1]:find('me you saw',1,true))
assert(#env.topics(book,{hist_figure_id=304})==0)
a.pos.x=6;assert(#options()==0)
print('Only an examined visible, adjacent engraving yields a reusable original design and artist clue.')
