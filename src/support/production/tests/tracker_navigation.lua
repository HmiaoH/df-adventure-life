local book={orders={{site=2}},quests={{home=3}}}
local owner=9
local main_reads,journal_reads,book_reads,opened=0,0,0,0
local displayed
local sites={
    [2]={name='Eastgate',pos={x=0,y=0},global_min_x=10,global_max_x=10,global_min_y=5,global_max_y=5},
    [3]={name='Southgate',pos={x=0,y=0},global_min_x=5,global_max_x=5,global_min_y=10,global_max_y=10},
}
local modules={
    components={enabled=function(name) return name=='interaction' end},
    world_sites={name=function(site) return site.name end},
    quests={describe=function(quest)
        assert(quest==book.quests[1])
        return {title='Deliver the request'}
    end},
    quest_log={
        active_pin=function(current) return current.pinned,current.quests[current.pinned.index] end,
        open_pinned_request=function(current,index)
            assert(current==book and index==1)
            opened=opened+1
        end,
    },
    journal_outliner={
        refresh=function(pin) displayed=pin end,
        position=function() end,
        clicked=function(pin) return pin.id==owner..'/1' end,
    },
    ['resident-contracts']={current_book=function()
        book_reads=book_reads+1
        return book,owner
    end},
}
local mode={Travel=1,TravelSleep=2}
local focus='dungeonmode/Travel'
local env=setmetatable({
    df={ui_advmode_menu=mode,world_site={find=function(id) return sites[id] end},
        global={adventure={menu=mode.Travel,travel_origin_x=15,travel_origin_y=15,
            player_army_id=-1,travel_not_moved=1}}},
    dfhack={isWorldLoaded=function() return true end,world={isAdventureMode=function() return true end},
        gui={matchFocusString=function(name) return name==focus end},utf2df=function(text) return text end},
    require=function() return {} end,
    reqscript=function(path)
        local name=path:match('[^/]+$')
        if name=='resident-contracts' then main_reads=main_reads+1 end
        if name=='quest_log' then journal_reads=journal_reads+1 end
        return assert(modules[name],path)
    end,
    defclass=function() return {ATTRS=function() end} end,
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/tracker.lua','t',env))()
local heading={updateLayout=function() end}
local compass={subviews={direction=heading}}
local navigation=setmetatable({subviews={compass=compass,summary={}}}, {__index=env.Navigation})

navigation:onRenderBody()
navigation:onRenderBody()
assert(main_reads==1 and book_reads==2 and journal_reads==0 and not displayed and not compass.visible)

book.pinned={kind='order',index=1,location='origin'}
navigation:onRenderBody()
assert(compass.visible and heading.text_to_wrap=='East' and journal_reads==0 and not displayed)

book.pinned={kind='quest',index=1,location='origin'}
navigation:onRenderBody()
navigation:onRenderBody()
assert(compass.visible and heading.text_to_wrap=='South')
assert(displayed.caption=='Pinned: Deliver the request' and main_reads==1 and journal_reads==1)
focus='dungeonmode/Default'
assert(navigation:onInput{_MOUSE_L=true} and opened==1 and main_reads==1 and journal_reads==1)

book,owner={quests={{home=2}},pinned={kind='quest',index=1,location='origin'}},15
navigation:onRenderBody()
assert(displayed.id=='15/1' and heading.text_to_wrap=='East' and main_reads==1 and journal_reads==1)
book.pinned=nil
navigation:onRenderBody()
assert(not displayed and not compass.visible and main_reads==1 and journal_reads==1)

print('The navigation overlay reuses module references while reading the current order or quest pin on each frame.')
