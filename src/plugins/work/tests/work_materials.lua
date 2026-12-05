-- Material selection reports why it is empty, returns to the site picker when
-- no material exists, and reopens the material list when a pick is refused.
local adv={id=42,pos={x=10,y=10,z=0},hist_figure_id=7}
local shown,restored,menus,pending={},0,{},nil
local materials_result,materials_reason={},{}
local begin_reason='The selected material is no longer available.'
local jobs={
    materials=function() return materials_result,materials_reason end,
    tools_for=function() return {} end,
    begin=function() return nil,begin_reason end,
}
local modules={
    ['resident-contracts']={get_book=function() return {} end},
    ['internal/resident-contracts/fort_jobs']=jobs,
    ['internal/resident-contracts/feedback']={show=function(text) shown[#shown+1]=text end},
    ['internal/resident-contracts/build_cursor']={},
    ['internal/resident-contracts/build_palette']={},
    ['internal/resident-contracts/native_construction']={},
    ['internal/resident-contracts/native_build_materials']={show=function() return false end},
    ['internal/resident-contracts/construction_layout']={},
    ['internal/resident-contracts/map_menu']={open_choices=function(_,rows,back)
        menus[#menus+1]={rows=rows,back=back}
    end},
}
local screen_base={show=function(self) self.shown=true;return self end,dismiss=function() end}
local desk_class
local env=setmetatable({
    DEFAULT_NIL={},
    df={global={gps={graphical_interface={}},adventure={}}},
    dfhack={
        isMapLoaded=function() return true end,
        world={isAdventureMode=function() return true end,getAdventurer=function() return adv end},
        gui={matchFocusString=function() return true end},
        timeout=function(_,_,fn) pending=fn;return 1 end,
        df2utf=function(s) return s end,
        utf2df=function(s) return s end,
    },
    require=function(name)
        if name=='gui' then return {Screen=screen_base} end
        if name=='gui.widgets' then return {} end
        if name=='plugins.overlay' then return {OverlayWidget={}} end
        error(name)
    end,
    reqscript=function(name) return assert(modules[name],name) end,
    defclass=function(_,base)
        local class={}
        class.ATTRS=function() end
        if base==screen_base then desk_class=class end
        return setmetatable(class,{__index=base,__call=function(_,attrs)
            local obj=setmetatable({}, {__index=class})
            if attrs then for k,v in pairs(attrs) do obj[k]=v end end
            return obj
        end})
    end,
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/work_ui.lua','t',env))()
desk_class.place_blueprint=function() restored=restored+1 end

local function desk()
    return setmetatable({
        category='build',owner=adv.hist_figure_id,
        choice={recipe='wall',pos={x=11,y=10,z=0}},
        cursor={pos={x=11,y=10,z=0}},blueprint={recipe='wall'},
        preview_site=function() end,context=function() return adv,{} end,dismiss=function() end,
    }, {__index=desk_class})
end

-- No usable material: report the reason and reopen the site picker.
materials_result,materials_reason={},'The matching material is forbidden, in use, or not yours.'
desk():choose_site()
assert(pending,'selection must be scheduled')
pending()
assert(shown[#shown]==materials_reason and restored==1 and #menus==0)

-- A refused material pick reopens the material list instead of closing.
materials_result,materials_reason={{id=99,label='wood',source='inventory'}},nil
desk():choose_site()
pending()
assert(#menus==1 and #menus[1].rows==2)
menus[1].rows[#menus[1].rows].run()
assert(shown[#shown]==begin_reason and #menus==2 and restored==1)
assert(#menus[2].rows==2)
print('Material pickers explain empty lists, return to the site screen and stay open after a refused pick.')
