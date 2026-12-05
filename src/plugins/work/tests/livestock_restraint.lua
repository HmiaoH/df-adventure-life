local function p(x,y) return {x=x,y=y,z=5} end
local function same(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
local part={id=41,getType=function() return 'chain item' end,flags={on_ground=true},pos=p(2,3)}
local building={id=40,contained_items={{item=part,use_mode='permanent'}},jobs={},getType=function() return 'chain' end}
local animal={id=77,hist_figure_id=87,race=3,caste=1,pos=p(1,1),flags1={},relationship_ids={owner=10,dragger=-1},general_refs={}}
local actor={id=10,pos=p(2,4)}
local record={figure=87,race=3,caste=1,status='placed',restraint=40,
    placement={kind='restraint',part=41,site=9,x=482,y=483,z=25}}
local book={livestock={animals={['77']=record},restraints={['40']=77}}}
local mapped=true
local installs,moves,saves=0,0,0
local env=setmetatable({},{__index=_G})
function animal.general_refs:insert(_,ref) self[1]=ref end
function env.require(name)
    assert(name=='dfhack.buildings')
    return {constructBuilding=function() installs=installs+1 end}
end
function env.reqscript(name)
    if name=='resident-contracts' then return {save=function() saves=saves+1 end} end
    if name:find('livestock_access') then
        return {at=function() return p(2,3) end,complete=function() return true end,ready=function() return true end,
            reachable=function() return true end,walkable=function() return true end,movable=function() return true end}
    end
    if name:find('world_sites') then return {local_site=function() return {id=9} end} end
    if name:find('map_position') then return {same=same} end
    if name:find('livestock_identity') then return {place=function(u,r) assert(u==animal and r==record) end} end
    return {}
end
local function teleport(u,pos)
    assert(u==animal)
    moves=moves+1
    u.pos=pos
    u.flags1.chained=false
    u.general_refs[1]=nil
    building.chained,building.assigned=nil,nil
    return true
end
local function link()
    return {getBuilding=function(self) return self.building_id==building.id and building end}
end
env.df={building_type={Chain='chain'},general_ref_type={BUILDING_CHAIN='chain link'},item_type={CHAIN='chain item'},
    unit_relationship_type={PetOwner='owner',Dragger='dragger'},building_item_role_type={PERM='permanent'},
    ui_advmode_menu={Default='map'},global={adventure={menu='map'},world={map={region_x=10,region_y=10,region_z=20}}},
    item={find=function(i) return i==part.id and part end},
    building={find=function(id) return mapped and id==building.id and building end},
    unit={find=function(id) return id==animal.id and animal end},
    general_ref_building_chainst={new=link}}
env.dfhack={isMapLoaded=function() return true end,
    units={isActive=function() return true end,isAlive=function() return true end,isTame=function() return true end,
        getGeneralRef=function(u) return u.general_refs[1] end,teleport=teleport,getReadableName=function() return 'animal' end},
    buildings={findAtTile=function() return mapped and building end}}
assert(loadfile('scripts/internal/resident-contracts/livestock_pen.lua','t',env))()

mapped=false
part.pos=p(3,3)
assert(not env.update(book,actor) and installs==0 and moves==0)
part.pos=p(2,3)
mapped=true
building.contained_items[1].use_mode='temporary'
assert(not env.update(book,actor) and installs==0 and moves==0)
building.contained_items[1].use_mode='permanent'
animal.relationship_ids.owner=12
assert(not env.update(book,actor) and moves==0)
animal.relationship_ids.owner=actor.id
assert(env.update(book,actor) and moves==1 and installs==0)
assert(building.chained==animal and building.assigned==animal and animal.flags1.chained)
assert(animal.general_refs[1]:getBuilding()==building and same(animal.pos,p(2,3)))
env.map_loaded()
assert(not env.update(book,actor) and moves==1 and installs==0)
assert(env.untie(actor,book,building.id,animal.id) and moves==2 and saves==1)
env.map_loaded()
assert(not env.update(book,actor) and not env.untie(actor,book,building.id,animal.id) and moves==2 and installs==0)
assert(not animal.flags1.chained and not building.chained and not record.placement)
print('Restraint recovery checks the original part and owner, preserves native links, and respects untie across loads.')
