-- The native reader is only asked to open layouts whose graph is intact.
local works={}
local function ref(target) return {kind='written',written_content_id=target} end
local function reindex(values)
    local out,count={},0
    for index,value in ipairs(values or {}) do out[index-1]=value;count=count+1 end
    return setmetatable(out,{
        __len=function() return count end,
        __index=function(_,index)
            if type(index)=='number' then error(('DFHack vector index %d out of bounds'):format(index)) end
        end,
        __ipairs=function()
            return function(_,i)
                i=i+1
                if i<count then return i,out[i] end
            end,nil,-1
        end,
    })
end
local function work(id,pages,refs,aux,chapter)
    local w={id=id,title='Work '..id,type=1,author=7,author_roll=0,chapter_number=chapter or -1,
        section_number=-1,page_start=pages[1],page_end=pages[2],refs=reindex(refs),ref_aux=reindex(aux)}
    works[id]=w
    return w
end
local env=setmetatable({},{__index=_G})
local store={}
env.df={
    written_content={find=function(id) return works[id] end},
    general_ref_written_contentst={is_instance=function(_,r) return r and r.kind=='written' end},
    general_ref_historical_eventst={is_instance=function() return false end},
    itemimprovement_writingst={is_instance=function(_,i) return i and i.kind=='writing' end},
    itemimprovement_pagesst={is_instance=function(_,i) return i and i.kind=='pages' end},
    writing_role_type={Subject=1,Chapter=2},
    global={cur_year=3,cur_year_tick=40},
}
env.dfhack={
    printerr=function(...) end,
    persistent={getWorldData=function(k,default) return store[k] or default end,
        saveWorldData=function(k,v) store[k]=v end},
}
env.reqscript=function()
    return {medium=function(item) return item.medium end,
        content_ids=function(item) return item.ids or {} end}
end
assert(loadfile('scripts/internal/resident-contracts/book_health.lua','t',env))()
local health=env

local function item(medium,ids)
    local imp={kind='writing',contents={}}
    for _,id in ipairs(ids) do imp.contents[#imp.contents+1]=id end
    return {id=60,medium=medium,improvements={imp},ids=ids}
end

-- A healthy single work.
work(1,{1,4})
local good=item('quire',{1})
local debug=health.inspect(good); assert(#debug==0 and health.safe(good))

-- A missing content id blocks the native reader.
work(2,{1,4})
local dangling=item('quire',{2,99})
local issues=health.inspect(dangling)
assert(#issues==1 and issues[1].code=='dangling_content' and health.blocking(issues) and not health.safe(dangling))

-- An unequal reference vector.
work(3,{1,4},{ref(1)},{})
local unequal=item('quire',{3})
issues=health.inspect(unequal)
assert(#issues==1 and issues[1].code=='ref_aux_mismatch' and health.blocking(issues))

-- A chapter cycle.
work(4,{1,4},{ref(5)},{2})
work(5,{5,8},{ref(4)},{2},1)
local cyclic=item('quire',{4})
issues=health.inspect(cyclic)
local found=false
for _,entry in ipairs(issues) do if entry.code=='chapter_cycle' then found=true end end
assert(found and not health.safe(cyclic))

-- Page order and negative pages.
work(6,{5,3})
local inverted=item('quire',{6})
issues=health.inspect(inverted)
assert(issues[1].code=='page_order')
work(7,{-1,-1})
local negative=item('quire',{7})
issues=health.inspect(negative)
assert(issues[1].code=='negative_page_on_pages')

-- A scroll only carries one continuous work.
work(8,{1,4})
work(9,{5,8})
local scroll=item('scroll',{8,9})
issues=health.inspect(scroll)
assert(issues[1].code=='multi_content_scroll' and health.blocking(issues))

print('book health regressions passed')
