local choices,surfaces,tools,clicked={}, {}, {}, {}
local adv,pos,book={}, {}, {}
local lesson_image
local interaction=true
local main={
    get_book=function(a) assert(a==adv);return book end,
    save=function() clicked.saved=true end,
    begin_timed_work=function(a,n) assert(a==adv and n==nil);clicked.started=true end,
}
local jobs={
    dig_choices=function(a,p) assert(a==adv and p==pos);return {table.unpack(choices)} end,
    surface_choices=function(a,p) assert(a==adv and p==pos);return surfaces end,
    tools_for=function(a,c) assert(a==adv and (c==choices[1] or c==surfaces[1]));return tools end,
    begin=function(b,a,c)
        assert(b==book and a==adv and (c==choices[1] or c==surfaces[1]))
        clicked.tool,clicked.art=c.tool_id,c.art_spec
        if c.tool_id==4 then return nil,'The excavation tile has changed.' end
        return {state='active'}
    end,
}
local modules={['internal/resident-contracts/hands']={cart_recorded=function() return false end},['internal/resident-contracts/engraving_study']={add_rows=function()end},['resident-contracts']=main,
    ['internal/resident-contracts/fort_jobs']=jobs,
    ['internal/resident-contracts/components']={enabled=function(name) assert(name=='interaction');return interaction end},
    ['internal/resident-contracts/feedback']={show=function(s) clicked.message=s end},
    ['internal/resident-contracts/art_editor']={open=function(a,title,confirm)
        assert(a==adv and title=='Specify image');clicked.confirm=confirm
    end},
    ['internal/resident-contracts/craft_learning']={image_for_surface=function(b,a,p)
        assert(b==book and a==adv and p==pos)
        return lesson_image,'the agreed subject'
    end},
}
local menu=setmetatable({reqscript=function(name) return assert(modules[name]) end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/dig_menu.lua','t',menu))()
local rows,picks={},nil
local back=function() end
local function open(r,parent) assert(parent==back);picks=r end
menu.add_rows(rows,adv,pos,open,back)
assert(#rows==0)
choices={{label='Carve up stairs'}}
menu.add_rows(rows,adv,pos,open,back)
assert(#rows==1 and rows[1].text=='Carve up stairs')
rows[1].run()
assert(clicked.message=='Wield a pick to continue.' and not clicked.started)
tools={{id=4,label='iron pick'},{id=5,label='iron pick'}}
rows[1].run()
assert(#picks==2 and picks[1].text=='iron pick #4' and picks[2].text=='iron pick #5')
picks[1].run()
assert(clicked.tool==4 and clicked.message=='The excavation tile has changed.' and not clicked.saved)
picks[2].run()
assert(clicked.tool==5 and clicked.saved and clicked.started)
tools={}
surfaces={{label='Smooth stone wall',category='surface'}}
rows={}
menu.add_rows(rows,adv,pos,open,back)
assert(#rows==2 and rows[2].text=='Smooth stone wall')
rows[2].run()
assert(clicked.message=='Hold a small knife to continue.')

surfaces={{label='Engrave stone wall',category='surface',engraving=true,pos=pos}}
tools={{id=9,label='iron carving knife'}}
rows={}
menu.add_rows(rows,adv,pos,open,back)
clicked.tool,clicked.saved,clicked.started=nil,nil,nil
rows[2].run()
assert(clicked.confirm and not clicked.tool and not clicked.saved and not clicked.started)
local design={type=3,id=55,subid=3}
clicked.confirm(design)
assert(clicked.tool==9 and clicked.art==design and clicked.saved and clicked.started)
lesson_image={type=0,id=55,subid=-1}
clicked.tool,clicked.art,clicked.confirm=nil,nil,nil
rows[2].run()
assert(#picks==2 and picks[1].text=='Use the lesson subject the agreed subject')
picks[2].run()
assert(clicked.confirm and not clicked.art)
picks[1].run()
assert(clicked.tool==9 and clicked.art==lesson_image)
interaction=false
modules['internal/resident-contracts/engraving_study']=nil
modules['internal/resident-contracts/craft_learning']=nil
assert(loadfile('scripts/internal/resident-contracts/dig_menu.lua','t',menu))()
rows,picks={},nil
clicked.confirm,clicked.art=nil,nil
menu.add_rows(rows,adv,pos,open,back)
rows[2].run()
assert(clicked.confirm and not picks)
clicked.confirm(design)
assert(clicked.tool==9 and clicked.art==design)
print('Right-click excavation preserves the selected pick. Engraving waits for a confirmed image before starting work.')
