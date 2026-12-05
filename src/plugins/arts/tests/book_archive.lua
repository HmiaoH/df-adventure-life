-- Archival export works after the medium and native works disappear.
local function vector(values)
    return setmetatable({}, {
        __len=function() return #values end,
        __index=function(_,index) return values[index+1] end,
        __ipairs=function() return function(_,index)
            index=index+1
            if values[index+1] then return index,values[index+1] end
        end,nil,-1 end,
    })
end

local function clone(value)
    if type(value)~='table' then return value end
    local copy={}
    for key,field in pairs(value) do copy[key]=clone(field) end
    return copy
end

local function instance(tag)
    return {is_instance=function(_,ref) return ref.tag==tag end}
end

local content_by_id,worlds={},{{},{}}
local world=1
local loaded=true
local work_reads,messages,output,errors={},{},{},{}
local locked={}
local module={}
local env
local storage='resident-contracts/book-archive/v1'
local function module_for(name)
    local id=name:match('[^/]+$')
    if not module[id] then
        module[id]=setmetatable({},{__index=env})
        assert(loadfile('scripts/internal/resident-contracts/'..id..'.lua','t',module[id]))()
    end
    return module[id]
end

env=setmetatable({
    df={item_type={BOOK=1},written_content_type={Essay=1,[1]='Essay'},
        written_content={find=function(id)return content_by_id[id] end},
        historical_figure={find=function(id) if id==11 then return {name='Writer'} end end},
        general_ref_written_contentst=instance('chapter'),general_ref_historical_eventst=instance('event'),
        writing_role_type={Chapter=1}},
    dfhack={
        persistent={getWorldData=function(key,default)
            if key:find('/work/',1,true) then work_reads[#work_reads+1]=key end
            return clone(worlds[world][key] or default)
        end,
        getWorldDataString=function(key) return worlds[world][key] and 'persisted' end,
        saveWorldData=function(key,value) worlds[world][key]=clone(value) end},
        df2utf=function(text) return text end,
        translation={translateName=function(name) return name end},
        getSavePath=function() return ('/fixture/save/region%d'):format(world) end,
        getConfigPath=function() return '/fixture/dfhack-config' end,
        isWorldLoaded=function() return loaded end,
        printerr=function(error) errors[#errors+1]=error end,
        filesystem={mkdir_recursive=function() return true end,
            exists=function(path) return output[path]~=nil or locked[path]~=nil end,
            listdir=function() return {} end,
            mkdir=function(path) if locked[path] then return false end;locked[path]=true;return true end,
            rmdir=function(path) locked[path]=nil;return true end},
    },
    io={open=function(path,mode)
        assert(mode=='wb')
        return {write=function(_,text) output[path]=text;return true end,close=function() return true end}
    end},
    os={rename=function(source,dest)
        assert(not output[dest]);output[dest],output[source]=output[source],nil;return true
    end,remove=function(path) output[path]=nil;return true end},
    qerror=function(message) error(message,0) end,
    print=function(message) messages[#messages+1]=message end,
    require=function() return {} end,
    reqscript=function(name)
        if name:match('/written_items$') then return {
            medium=function(item)return item.ids and 'quire' end,content_ids=function(item)return item.ids end,
        } end
        if name:match('/work_subjects$') then return {describe=function()end,title=function()end} end
        if name:match('/books$') or name:match('/manuscripts$') or name:match('/book_archive$') then return module_for(name) end
        return {}
    end,
},{__index=_G})

local manuscripts=module_for('manuscripts')
local archive=module_for('book_archive')
local exporter=module_for('book_export')
local books=module_for('books')
local origin='player_manuscript_editor'
local function work(id,number,refs)
    local rows,roles={},{}
    for _,child in ipairs(refs or {}) do
        rows[#rows+1]={tag='chapter',written_content_id=child};roles[#roles+1]=1
    end
    local result={id=id,author=11,type=1,title='Manuscript #'..id,poetic_form=-1,chapter_number=number,
        section_number=-1,page_start=1,page_end=2,refs=vector(rows),ref_aux=vector(roles)}
    content_by_id[id]=result
    return result
end

local root=work(100,-1,{102,101})
local late,early=work(101,2),work(102,1)
local body='雨停了。\n\n我记下这一天。\n末行。'
manuscripts.publish{
    {work=root,content={genre='free_journal',title='雨日札记',layout='chaptered',editor=origin}},
    {work=late,content={genre='free_journal',title='第二章',body='第二段。',origin=origin}},
    {work=early,content={genre='free_journal',title='第一章',body=body,nature='fact',origin=origin,
        section_fields={place='北门',date='春分',citations='手绘日历'}}},
}
local quire={id=400,ids={100,101,102}}
assert(books.is_personal_journal(quire))
archive.record(quire,root)
archive.record({id=401,ids=quire.ids},root)
assert(#errors==0 and worlds[1][storage].next_id==2)
assert(worlds[1][storage].works['102']==true and worlds[1][storage..'/work/102'].body==body)

local sequel=work(103,-1,{102,101,104})
local third=work(104,3)
local legacy=work(110,-1)
local recital=work(111,-1)
local native=work(112,-1)
manuscripts.publish{
    {work=sequel,content={genre='free_journal',title='雨日札记',layout='chaptered',editor=origin,previous=100}},
    {work=third,content={genre='free_journal',title='续章',body='隔天重返。',origin=origin}},
    {work=legacy,content={genre='chronicle',source='fact',title='旧编年史',body='这是旧档手写正文。'}},
    {work=recital,content={title='演出',body='演出笔记。',performance_fields={}}},
    {work=native,content={genre='chronicle',source='fact',title='只有原生资料'}},
}
archive.record({id=400,ids={103,101,102,104}},sequel)
assert(#archive.named('旧编年史')==1 and #archive.named('演出')==0 and #archive.named('只有原生资料')==0)
assert(#archive.named('雨日札记')==2 and #work_reads==0,'looking up the catalog does not load body keys')

content_by_id={}
manuscripts.reset()
archive.reset()
local old=archive.edition(1)
local exported=exporter.markdown(old)
assert(exported:find(body,1,true) and exported:find('章节性质：有据记述',1,true))
assert(exported:find('## 第一章',1,true)<exported:find('## 第二章',1,true))
assert(exported:find('地点：北门',1,true) and exported:find('引用：手绘日历',1,true))
assert(not exported:find('续章',1,true) and #work_reads==3)
assert(exporter.markdown(archive.edition(2)):find('隔天重返。',1,true))
local shown,ambiguity=pcall(exporter.run,'雨日札记')
assert(not shown and ambiguity:find('--edition',1,true) and #messages==2)
exporter.run('雨日札记','--edition','1')
exporter.run('--edition','1')
local path='/fixture/dfhack-config/resident-contracts/book-exports/book-edition-1-100'
assert(output[path..'.md']==exported and output[path..'-2.md']==exported and not next(locked))
loaded=false
assert(not pcall(exporter.run,'雨日札记'))
loaded,world=true,2
archive.reset()
manuscripts.reset()
assert(#archive.named('雨日札记')==0)
local travel=work(203,-1)
manuscripts.publish{{work=travel,content={genre='free_journal',journal_style='travel',title='晚云',
    native_name={native='Amud',translated='Cloud'},section_title='山间',editor=origin,origin=origin,
    layout='single',body='远山落雨。\n风过松林。'}}}
archive.record({id=403,ids={203}},travel)
local travel_export=exporter.markdown(archive.named('晚云')[1])
assert(travel_export:find('体裁：旅行日志',1,true) and travel_export:find('译名：Cloud',1,true))
assert(travel_export:find('## 山间\n\n远山落雨。\n风过松林。',1,true))
assert(not travel_export:find('章节性质',1,true))
print('Player manuscript archives retain ordered UTF-8 revisions across reload, independent of physical items and content refs.')
