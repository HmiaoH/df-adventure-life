local function vec(values)
    values=values or {}
    return setmetatable({insert=function(_,where,v)
        if where=='#' then values[#values+1]=v else table.insert(values,where+1,v) end
    end,erase=function(_,i) table.remove(values,i+1) end}, {
        __len=function() return #values end,
        __index=function(_,i) return values[i+1] end,
        __newindex=function(_,i,value) values[i+1]=value end,
        __ipairs=function() return function(_,i) i=i+1;if values[i+1] then return i,values[i+1] end end,nil,-1 end,
    })
end
local function clone(v)
    if type(v)~='table' then return v end
    local out={};for k,x in pairs(v) do out[k]=clone(x) end
    return out
end
local function instance(tag)
    return {is_instance=function(_,v) return v.tag==tag end}
end
local function work(id,author,event)
    return {id=id,author=author,title='Earlier Chronicle',refs=vec{{tag='event',event_id=event}}}
end
local function media(id,t,sub,improvements)
    local item={id=id,t=t,sub=sub,improvements=vec(improvements),flags={},specific_refs={},world_data_id=-1}
    function item:getType() return self.t end
    function item:getSubtype() return self.sub end
    function item:getActualMaterial() return 30 end
    function item:getActualMaterialIndex() return 12 end
    function item:getStackSize() return 1 end
    function item:hasWriting()
        for _,imp in ipairs(self.improvements) do if #imp.contents>0 then return true end end
        return false
    end
    function item:getMagic() return nil end
    return item
end
local SCROLL,QUIRE,TOOL,BOOK=2,3,10,11
local other=work(3,44,66)
local works=vec{other}
local event={[32]={year=8,getType=function() return 0 end},[66]={year=12,getType=function()return 0 end},
    [68]={year=18,getType=function() return 0 end}}
local a={id=4,hist_figure_id=9,pos={x=2,y=3,z=4},inventory={},status2={limbs_grasp_count=2},
    counters={stunned=0,unconscious=0,webbed=0},job={}}
local p={open=true,un=a,mode=4,relevant_id=7,choice=vec{{id=32,type=9,list_name='  The founding of Hallplanks in 8.  '},
    {id=68,type=8,list_name='Unrelated native choice'}, {id=98,type=9,list_name='Dangling event'}}}
local world={written_contents={all=works}}
local prefix='resident-contracts/books/v1'
local stored,skill,announcements=nil,3,{}
local editions_key='resident-contracts/manuscript-editions/v1'
local stored_editions
local generated={}
local remembered={}
local works_ref={is_instance=function(self,r) return r.tag=='work' or r.new==self end}
local knowledge={known_written_contents=vec()}
local adventurer_book={}
local env
local modules={}
env=setmetatable({df={
    new=function(t) assert(t=='string');return {value='',delete=function() end} end,
    global={world=world,written_content_next_id=4,game={main_interface={adventure={perform=p}}}},
    history_event={find=function(id) return event[id] end},history_event_type={[0]='CREATED_SITE'},
    history_event_context={new=function() return {delete=function() end} end},
    written_content={find=function(id) for _,w in ipairs(works) do if w.id==id then return w end end end,
        new=function() return {refs=vec(),ref_aux=vec(),styles=vec(),style_strength=vec(),delete=function() end} end},
    historical_figure={find=function(id) if id==9 or id==44 then return {info={known_info=knowledge}} end end},
    item_type={BOOK=BOOK,TOOL=TOOL},job_skill={WRITING=1,PROSE=2,attrs={[15]={caption='Carpentry'}}},skill_rating={Legendary=15},
    written_content_type={Chronicle=2,Essay=3,ShortStory=4,Biography=5,Guide=6,CulturalHistory=7,Manual=8,Poem=9},
    written_content_style={Concise=14},writing_style_modifier_type={Somewhat=1},
    world_site={find=function(id) return id==73 and {id=id} end},general_ref_sitest={},
    general_ref_historical_figurest={},general_ref_item_type={},
    job_art_specifier_type={None=-1,HistoricalFigure=0,Site=1,Entity=2,ArtImage=3},
    itemimprovement_writingst=setmetatable({new=function() return {tag='writing',contents=vec(),delete=function() end} end},
        {__index=instance('writing')}),itemimprovement_pagesst=instance('pages'),
    general_ref_historical_eventst={is_instance=function(_,r) return r.tag=='event' or r.event_id~=nil end,
        new=function() return {delete=function() end,generateTitle=function(r,form,out)
            assert(form==2 and event[r.event_id]);generated[#generated+1]=r.event_id
            out.value=({[32]='A Record of Hallplanks',[68]='Hallplanks: Fact or Fiction?'})[r.event_id] or ''
        end} end},general_ref_written_contentst=works_ref,
    writing_role_type={Subject=0,Chapter=1},performance_menu_mode_type={STORY_EVENTS=4},performance_menu_choice_type={STORY_EVENT=9},
    job_type={ProcessPlants=53},improvement_type={PAGES=7,ITEMSPECIFIC=8},itemimprovement_specific_type={ROLLERS=1},
    reaction_product_itemst=instance('product'),reaction_product_item_improvementst=instance('improvement')},
    dfhack={isMapLoaded=function() return true end, maps={getTileBlock=function() return {} end},df2utf=function(s) return s end,
        utf2df=function(s) return s:gsub('史','?') end,units={isDead=function() return false end,getNominalSkill=function() return skill end,
            getEffectiveSkill=function() return skill end},
        items={findSubtype=function(token) return ({['TOOL:ITEM_TOOL_QUIRE']=QUIRE,['TOOL:ITEM_TOOL_SCROLL']=SCROLL})[token] or -1 end,
            getBookTitle=function(item)
                if item.title then return item.title end
                for _,imp in ipairs(item.improvements) do for _,id in ipairs(imp.contents) do
                    for _,written in ipairs(works) do if written.id==id and written.title~='' then return written.title end end
                end end
                return ''
            end,
            getContainedItems=function() return {} end,getOwner=function(item) return item.owner end,getReadableDescription=function() return 'quire' end},
        persistent={getWorldData=function(k,def)
                if k==editions_key then return clone(stored_editions or def) end
                assert(k==prefix)
                return clone(stored or def)
            end,
            saveWorldData=function(k,d)
                if k==editions_key then stored_editions=clone(d);return end
                assert(k==prefix)
                stored=clone(d)
            end}},
    require=function()
        return {call_with_string=function(e,method) assert(method=='getSentence');return 'A native event in '..e.year end,
            insert_sorted=function(vector,id) vector:insert('#',id) end}
    end,
    reqscript=function(path)
        local name=path:match('[^/]+$')
        if name=='written_items' or name=='workshop_book_recipes' or name=='manuscripts' then
            if not modules[name] then
                local module=setmetatable({},{__index=env})
                assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',module))()
                modules[name]=module
            end
            return modules[name]
        end
        if path=='resident-contracts' then return {get_book=function() return adventurer_book end} end
        if path:match('/trade$') then return {inventory=function(actor) return actor.inventory end} end
        if path:match('/hands$') then return {cart_busy=function() return false end} end
        if path:match('/work_clock$') then
            local active=false
            return {instance=function()
                return {
                    start=function() active=true;return true end,
                    stop=function() active=false end,
                    is_active=function() return active end,
                    update=function(_,_,advance) advance(20) end,
                }
            end}
        end
        if path:match('/art_knowledge$') then return {authored=function(_,text,item) assert(text and item) end,
            copied=function(_,item,contents) assert(item and #contents>0) end} end
        if path:match('/work_subjects$') then return {
            book_title=function(spec,kind) return spec.name,kind or 3 end,
            attach=function(w,spec) w.refs:insert('#',{tag='figure',id=spec.id});w.ref_aux:insert('#',0);return true end,
            remember=function(w,spec) remembered[w.id]=spec end,
            specification=function(w) return remembered[w.id] end,
        } end
        return {show=function(msg) announcements[#announcements+1]=msg end}
    end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/books.lua','t',env))()
local books=env
local original=media(90,TOOL,QUIRE)
local own_copy=media(91,TOOL,SCROLL)
local foreign=media(92,BOOK,-1,{{tag='pages',contents=vec{3}}})
local foreign_copy=media(93,TOOL,QUIRE)
a.inventory={original,own_copy,foreign,foreign_copy}
assert(not books.write(a,90,32))
books.update(a)
assert(stored.known['9']['32']=='The founding of Hallplanks in 8.')
assert(stored.known['9']['68']==nil and stored.known['9']['98']==nil)
assert(books.event_title(a,32)=='The founding of Hallplanks in 8.')
assert(books.event_title(a,66)=='A native event in 12')
assert(not books.learn(a,999,'not a valid event'))
skill=0
assert(not books.write(a,90,32,' \t ') and #works==1 and not original:hasWriting())
assert(not books.write(a,90,32,'史') and #works==1 and not original:hasWriting())
assert(books.write(a,90,32,'Hallplanks Chronicles'))
skill=3
assert(original:hasWriting() and not books.write(a,90,32))
local actual=works[1]
assert(actual.author==a.hist_figure_id and actual.refs[0].event_id==32 and actual.type==2)
assert(books.copy(a,91,90) and books.copy(a,93,92))
assert(#generated==0 and actual.page_start==1 and actual.page_end==1)
assert(#works==2 and foreign_copy.improvements[0].contents[0]==3 and other.author==44)
assert(not books.append(a,91,68) and not books.append(a,90,32) and not books.append(a,90,68))
assert(books.learn(a,68,'Another Hallplanks event'))
assert(books.append(a,90,68) and #works==3)
assert(actual.title=='Hallplanks Chronicles' and #actual.refs==1 and actual.refs[0].event_id==32)
assert(generated[1]==68 and works[2].title=='Hallplanks: Fact or Fiction?')
assert(works[2].page_start==2 and works[2].page_end==2)
assert(#original.improvements[0].contents==2 and works[2].refs[0].event_id==68)
assert(#own_copy.improvements[0].contents==1 and own_copy.improvements[0].contents[0]==actual.id)
local reports=books.offers(a)
assert(reports[1].authored and reports[1].title=='Hallplanks Chronicles' and reports[1].event_ids[1]==32 and reports[1].event_ids[2]==68)
assert(reports[2].is_copy and not reports[2].authored and reports[2].author_id==a.hist_figure_id and #reports[2].event_ids==1)
assert(reports[4].author_id==44 and reports[4].copied_by_actor and reports[4].event_ids[1]==66)
local bound=media(94,BOOK,-1,{{tag='pages',contents=vec{3}}})
books.binding_completed({inputs={{id=93}}},bound)
a.inventory[4]=bound
books.reset()
reports=books.offers(a)
assert(reports[4].is_copy and reports[4].copied_by==9 and reports[4].author_id==44 and reports[4].form=='book')
bound.flags.artifact=true
bound.title='A fortress library binding'
assert(#books.offers(a)==3)
assert(#books.offers(a,true)==4 and not books.offers(a,true)[4].transferable)
assert(books.offers(a,true)[4].title==bound.title)
local pages={tag='improvement',probability=100,improvement_type=7}
assert(books.products_for{code='BIND_BOOK',products=vec{{tag='product',probability=100,item_type=BOOK,count=1},pages}}[1]==BOOK)
local wrong=media(95,TOOL,0)
assert(not books.matches_product('MAKE_QUIRE',wrong) and books.matches_product('BIND_BOOK',bound))
local default_scroll=media(96,TOOL,SCROLL)
a.inventory[#a.inventory+1]=default_scroll
assert(books.add_rows==nil, 'writing is absent from map context menus')
assert(books.inventory_medium(a,default_scroll.id)==default_scroll)
assert(books.write(a,default_scroll.id,32))
assert(default_scroll:hasWriting() and generated[2]==32 and #generated==2)
assert(works[3].title=='A Record of Hallplanks' and works[3].page_start==-1 and works[3].page_end==-1)
assert(books.event_title(a,32)=='The founding of Hallplanks in 8.')
local unresolved=media(97,TOOL,QUIRE)
a.inventory[#a.inventory+1]=unresolved
assert(books.learn(a,66,'A native event in 12'))
local ok,reason=books.write(a,97,66)
assert(not ok and reason:find('custom title',1,true) and not unresolved:hasWriting() and #works==4)
assert(not books.append(a,90,66) and #original.improvements[0].contents==2 and #works==4)

local volume_quire,volume_copy,standalone_scroll=media(98,TOOL,QUIRE),media(99,TOOL,QUIRE),media(100,TOOL,SCROLL)
table.insert(a.inventory,volume_quire);table.insert(a.inventory,volume_copy);table.insert(a.inventory,standalone_scroll)
local subject={type=0,id=103,name='Adventures of Urist'}
assert(not books.write_subject(a,100,subject,{kind=5,volume=true,pages=4}))
assert(not books.write_subject(a,98,subject,{kind=7,volume=true,pages=4}))
assert(not books.write_subject(a,98,subject,{kind=5,volume=true,pages=9}))
assert(books.write_subject(a,100,subject,{kind=3}))
assert(works[4].type==3 and works[4].page_start==-1 and works[4].page_end==-1)
assert(books.write_subject(a,98,subject,{kind=5,volume=true,pages=4}))
local volume,chapter_one=works[5],works[6]
assert(volume.type==5 and volume.chapter_number==-1 and volume.page_start==1 and volume.page_end==4)
assert(chapter_one.chapter_number==1 and chapter_one.page_start==1 and chapter_one.page_end==4)
assert(volume.ref_aux[1]==1 and volume.refs[1].written_content_id==chapter_one.id)
assert(remembered[volume.id]==subject and remembered[chapter_one.id]==subject)
books.reset()
assert(books.append_chapter(a,98,{event=68},12))
assert(not books.append_chapter(a,98,{event=68},1))
local chapter_two=works[7]
assert(chapter_two.chapter_number==2 and chapter_two.page_start==5 and chapter_two.page_end==16)
assert(volume.page_end==16 and volume.refs[2].written_content_id==chapter_two.id and volume.ref_aux[2]==1)
assert(volume.author==chapter_two.author and volume.author==a.hist_figure_id)
assert(chapter_two.refs[0].event_id==68 and chapter_two.ref_aux[0]==0)
assert(books.copy(a,99,98))
local ids=volume_copy.improvements[0].contents
assert(#ids==3 and ids[0]==volume.id and ids[1]==chapter_one.id and ids[2]==chapter_two.id)
assert(books.append_chapter(a,98,{type=0,id=104,name='Another resident'},4))
local revised,chapter_three=works[8],works[9]
local revised_ids=volume_quire.improvements[0].contents
assert(#revised_ids==4 and revised_ids[0]==revised.id and revised_ids[3]==chapter_three.id)
assert(revised.page_end==20 and chapter_three.page_start==17 and chapter_three.chapter_number==3)
assert(volume.page_end==16 and #volume.refs==3 and ids[0]==volume.id and #ids==3)
local bound_copy=media(101,BOOK,-1,{{tag='pages',count=1,contents=vec{volume.id,chapter_one.id,chapter_two.id}}})
books.binding_completed({inputs={{id=99}}},bound_copy)
assert(bound_copy.improvements[0].count==16 and #bound_copy.improvements[0].contents==3)
print('Books: known story IDs, native default titles and pagination, authorship, copied writing, binding provenance and offer eligibility passed.')

env.df.general_ref_knowledge_scholar_flagst=instance('scholar')
env.df.research_project_type={PHILOSOPHY_FLAG=0,PHILOSOPHY_FLAG2=1}
env.df.job_skill.READING=7
local reading=0
env.dfhack.units.getExperience=function(_,id,total) assert(id==7 and total);return reading end
local ref={tag='scholar',knowledge={flag_type=1,flag_data={flags_1={whole=32}}}}
local chapter={id=200,refs=vec{ref},ref_aux=vec{0}}
works:insert('#',chapter)
local thesis={id=201,refs=vec{{tag='work',written_content_id=200}},ref_aux=vec{0}}
works:insert('#',thesis)
local codex=media(202,BOOK,-1,{{tag='pages',contents=vec{201}}})
assert(not books.can_request_philosophy(a) and not books.contains_philosophy(codex))
reading=1
assert(books.can_request_philosophy(a))
thesis.ref_aux[0]=env.df.writing_role_type.Chapter
assert(books.contains_philosophy(codex))
ref.knowledge.flag_data.flags_1.whole=0
assert(not books.contains_philosophy(codex) and not books.can_request_philosophy(a))

local notes,transcription=media(203,TOOL,QUIRE),media(204,TOOL,SCROLL)
local product=media(205,BOOK,-1)
product.getMaker=function() return a.hist_figure_id end
env.df.item={find=function(id) if id==product.id then return product end end}
a.inventory={notes,transcription}
adventurer_book.craft_lessons={{id=1,owner=a.hist_figure_id,teacher=44,teacher_name='Urist',
    skill=15,label='Make bed',site=73,state='practice',
    demonstration={worker=44,items={151},native=188},
    practice={worker=a.hist_figure_id,items={205},native=199}}}
local notebook_draft={genre='manual',lesson=1,source='fact',sections={{pages=4,body='Join the frame.'}}}
local ready,_,issue=books.manuscript_prerequisite(a,notes.id,notebook_draft)
assert(not ready and issue=='genre')
assert(not books.write_notebook(a,adventurer_book,notes.id,1,4) and not notes:hasWriting())
adventurer_book.craft_lessons[1].state='reviewed'
assert(books.notebook_options(a)[1].label=='Make bed')
assert(books.manuscript_prerequisite(a,notes.id,notebook_draft)==notes)
assert(books.write_notebook(a,adventurer_book,notes.id,1,4,notebook_draft))
local content=env.df.written_content.find(books.physical_contents(notes)[1])
assert(content and content.author==a.hist_figure_id and content.type==env.df.written_content_type.Manual and content.page_end==4)
assert(env.reqscript('internal/resident-contracts/manuscripts').edition(content).content.body=='Join the frame.')
assert(content.refs[0].hist_figure_id==44 and content.refs[1].site_id==73 and content.refs[2].type==BOOK)
assert(books.copy(a,transcription.id,notes.id) and books.physical_contents(transcription)[1]==content.id)
books.reset()
local origin=assert(books.notebook(content))
assert(origin.teacher==44 and origin.skill==15 and origin.demonstration.job==188 and origin.practice.items[1]==205)
print('Reviewed craft lesson notebook: selected inventory medium, native references, physical transcriptions, and durable proof passed.')

local draft_quire,clean_copy=media(206,TOOL,QUIRE),media(207,TOOL,QUIRE)
a.inventory={draft_quire,clean_copy,transcription}
local model=env.reqscript('internal/resident-contracts/manuscripts')
local draft={genre='chronicle',chaptered=true,title='A Rainy Expedition',source='hearsay',
    event=32,fields={scope='One year',place='Hallplanks',sources='The keeper'},
    sections={{title='First report',event=32,pages=4,body='A witness at the gate.'},
        {title='Second report',event=68,pages=1,body='The keeper remembered both reports.'}}}
model.save_draft(a.hist_figure_id,draft_quire.id,draft)
model.reset()
local same_draft=model.draft(a.hist_figure_id,draft_quire.id)
assert(same_draft.fields.place=='Hallplanks' and same_draft.sections[2].event==68)
assert(not model.draft(10,draft_quire.id))
assert(not model.check(same_draft,'scroll',true))
local copy_media=books.copy_materials(a,transcription.id,true)
assert(#copy_media==1 and copy_media[1].id==clean_copy.id)
assert(#books.copy_materials(a,draft_quire.id,false)==0)
assert(not books.copy(a,draft_quire.id,transcription.id) and not draft_quire:hasWriting())
assert(books.start_writing(a,{action='manuscript',medium=draft_quire.id,draft=same_draft,duration=40}))
books.advance_writing(a)
assert(books.writing_task(a).elapsed==20 and not draft_quire:hasWriting())
books.reset()
assert(books.writing_task(a).elapsed==20 and books.start_writing(a))
books.advance_writing(a)
assert(not books.writing_task(a) and not model.draft(a.hist_figure_id,draft_quire.id))
local ids=books.physical_contents(draft_quire)
assert(#ids==3, 'publishing creates one volume and two sections once')
books.advance_writing(a)
assert(#books.physical_contents(draft_quire)==3)
local first=env.df.written_content.find(ids[2])
local second=env.df.written_content.find(ids[3])
assert(first.page_start==1 and first.page_end==4 and second.page_start==5 and second.page_end==5)
model.reset()
assert(model.edition(second).content.body=='The keeper remembered both reports.')
assert(books.copy(a,clean_copy.id,draft_quire.id))
assert(books.physical_contents(clean_copy)[3]==ids[3], 'physical copies retain edition and chapter identities')
local journal_scroll=media(208,TOOL,SCROLL)
a.inventory={journal_scroll}
assert(books.start_writing(a,{action='manuscript',medium=journal_scroll.id,duration=8,
    draft={genre='free_journal',journal_style='travel',title='渡口',
        native_name={native='Atir',translated='Ferry'},sections={{title='黄昏',pages=1,body='渡河。\n起雾。'}}}}))
books.advance_writing(a)
local journal=env.df.written_content.find(books.physical_contents(journal_scroll)[1])
local journal_content=model.edition(journal).content
assert(books.is_personal_journal(journal_scroll) and not books.writable(a,journal_scroll.id))
assert(journal.title=='渡口' and journal_content.section_title=='黄昏' and journal_content.body=='渡河。\n起雾。')
assert(journal_content.native_name.native=='Atir' and journal_content.native_name.translated=='Ferry')
local single,early_copy=media(209,TOOL,QUIRE),media(210,TOOL,QUIRE)
a.inventory={single,early_copy}
local authored={genre='essay',chaptered=false,layout_explicit=true,title='Private essays',source='fact',
    style={name='Concise',strength='Somewhat',skill='PROSE'},
    sections={{title='First',pages=1,body='The first entry.'},{title='Retained',pages=4,body='The second entry.'}}}
assert(books.start_writing(a,{action='manuscript',medium=single.id,duration=8,draft=authored}))
books.advance_writing(a)
books.reset()
model.reset()
local published=books.physical_contents(single)
local retained=model.draft(a.hist_figure_id,single.id)
assert(#published==1 and retained.base==published[1] and retained.sections[1].body=='The second entry.')
local first_work=env.df.written_content.find(published[1])
assert(first_work.styles[0]==14 and first_work.style_strength[0]==1)
assert(books.previous_chapters(a,single.id)[1].id==published[1])
local blank_scroll=media(213,TOOL,SCROLL)
a.inventory={single,early_copy,blank_scroll}
local info=assert(books.copy_summary(a,single.id,early_copy.id))
assert(info.title=='Private essays' and info.pages==1 and info.duration==8)
assert(not books.copy_summary(a,single.id,early_copy.id,true))
local filtered=books.copy_materials(a,single.id,true,true)
assert(#filtered==1 and filtered[1].id==blank_scroll.id)
assert(books.copy_summary(a,single.id,blank_scroll.id,true))
assert(books.copy(a,early_copy.id,single.id))
assert(books.start_writing(a,{action='manuscript',medium=single.id,duration=14,draft=retained}))
books.advance_writing(a)
local revised=books.physical_contents(single)
assert(#revised==3 and revised[2]==published[1] and #books.physical_contents(early_copy)==1)
assert(books.physical_contents(early_copy)[1]==published[1] and not model.draft(a.hist_figure_id,single.id))

local original_native=media(211,TOOL,QUIRE)
env.df.item.find=function(id) return id==original_native.id and original_native or nil end
a.inventory={original_native}
local pending=books.native_write_snapshot(a,original_native,3,{event=32})
env.df.ui_advmode_menu={Default=0,Travel=1}
env.df.adventure_game_loop_type={TAKING_INPUT=0}
local adv={menu=1,player_control_state=0,offload_timer=10,long_action_duration=3200,wait_timer=0,
    local_write_target_itid=original_native.id,local_write_writing_form=3,local_write_wcid=-1}
env.df.global.adventure=adv
assert(books.native_write_started(pending))
adv.local_write_target_itid=original_native.id+1
assert(not books.native_write_started(pending))
adv.local_write_target_itid=original_native.id
local resume=clone{native_book_write=pending}
books.reset()
assert(not books.update_native_write(resume,a) and resume.native_book_write,'native writing survives state reset')

local native=env.df.written_content.new()
native.id,native.title,native.type,native.author=pending.first,'Native essay',3,a.hist_figure_id
native.page_start,native.page_end=1,1
works:insert('#',native)
original_native.improvements:insert('#',{tag='writing',contents=vec{native.id}})
assert(not books.record_native_original(a,original_native,native.id+1,native.type))
assert(not books.writable(a,original_native.id),'same-author old content cannot be attributed to a new writing action')
a.inventory={}
original_native.flags.on_ground=true
original_native.pos=a.pos
assert(books.update_native_write(resume,a) and not resume.native_book_write,
    'the finished ground item wins over the engine travel state')
a.inventory={original_native}
original_native.flags.on_ground=false
assert(books.writable(a,original_native.id) and native.refs[0].event_id==32)
local artifact_ref={artifact_id=394}
local artifact={id=394,item=original_native,owner_hf=-1}
env.df.general_ref_type={IS_ARTIFACT=12}
env.df.artifact_record={find=function(id) return id==artifact.id and artifact or nil end}
env.dfhack.items.getGeneralRef=function(item,kind)
    return item==original_native and kind==env.df.general_ref_type.IS_ARTIFACT and artifact_ref or nil
end
original_native.flags.artifact=true
assert(books.writable(a,original_native.id),'old native original records can prove an exact artifact')
artifact.owner_hf=44
assert(not books.writable(a,original_native.id))
artifact.owner_hf=-1
original_native.flags.artifact_mood=true
assert(not books.writable(a,original_native.id))
original_native.flags.artifact_mood=false
assert(books.start_writing(a,{action='manuscript',medium=original_native.id,duration=8,
    draft={genre='essay',base=native.id,chaptered=true,source='fact',sections={{pages=1,body='Continuation.'}}}}))
books.advance_writing(a)
local artifact_contents=books.physical_contents(original_native)
assert(#artifact_contents==3 and artifact_contents[2]==native.id)
local _,_,artifact_mark=books.writable(a,original_native.id)
assert(artifact_mark.artifact==394 and artifact.item==original_native and original_native.flags.artifact)

local canceled=media(212,TOOL,QUIRE)
env.df.item.find=function(id) return id==canceled.id and canceled or nil end
a.inventory={canceled}
local aborted={native_book_write=books.native_write_snapshot(a,canceled,3,{event=32})}
adv.menu,adv.offload_timer,adv.long_action_duration=0,0,0
adv.local_write_target_itid=canceled.id
for _=1,11 do assert(not books.update_native_write(aborted,a) and aborted.native_book_write) end
assert(books.update_native_write(aborted,a) and not aborted.native_book_write and not canceled:hasWriting())

local native_scroll=media(213,TOOL,SCROLL)
local poem={id=90,author=44,title='Known poem',type=env.df.written_content_type.Poem,poetic_form=3}
works:insert('#',poem)
env.df.item.find=function(id) return id==native_scroll.id and native_scroll or nil end
a.inventory={native_scroll}
local inscription={native_book_write=books.native_write_snapshot(a,native_scroll,nil,nil,poem.id)}
adv.local_write_target_itid,adv.local_write_wcid,adv.offload_timer=native_scroll.id,poem.id+1,10
assert(not books.native_write_started(inscription.native_book_write))
adv.local_write_wcid=poem.id
assert(books.native_write_started(inscription.native_book_write))
native_scroll.improvements:insert('#',{tag='writing',contents=vec{poem.id}})
assert(books.update_native_write(inscription,a) and not inscription.native_book_write)
assert(stored.copies[tostring(native_scroll.id)].scribe==a.hist_figure_id and poem.author==44)
print('Versioned manuscript: per-author draft, resumed writing, native chapters, citations and copy identity passed.')
