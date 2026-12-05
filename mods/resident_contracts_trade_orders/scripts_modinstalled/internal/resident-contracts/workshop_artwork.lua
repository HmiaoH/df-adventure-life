--@ module=true
local J,W,B = df.job_type,df.workshop_type,df.building_type

-- Built-in detail options in DF 53.17. Statue-producing custom reactions
-- (such as clay statues) have their own job details and stay on that path.
function profile(job,building)
    if building:getType()~=B.Workshop then return end
    local station=building:getSubtype()
    local forge=station==W.MetalsmithsForge or station==W.MagmaForge
    if job==J.ConstructStatue and (station==W.Masons or forge) then
        return {tool='HAMMER'}
    end
    if job==J.MakeFigurine and (station==W.Craftsdwarfs or forge) then
        return {tool=forge and 'HAMMER' or 'CARVING_KNIFE'}
    end
    if job==J.SewImage and (station==W.Clothiers or station==W.Leatherworks) then
        return {tool='CARVING_KNIFE',sewing=true,
            improvement=station==W.Clothiers and 'SEWN_IMAGE' or 'ART_IMAGE'}
    end
    if job==J.DecorateWith and station==W.Craftsdwarfs then
        return {tool='CARVING_KNIFE',improvement='ART_IMAGE',choose_style=true}
    end
    if job==J.StudWith and forge or station==W.Jewelers and
            (job==J.EncrustWithGems or job==J.EncrustWithGlass or job==J.EncrustWithStones) then
        return {tool='HAMMER',improvement='ART_IMAGE',choose_style=true}
    end
end
