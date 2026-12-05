-- Display an Adventure report in DF's own top-center announcement panel.
--@ module=true
function present()
    if dfhack.isMapLoaded() and dfhack.world.isAdventureMode() then
        -- Let DF prepare and wrap its pending reports, including any native
        -- messages already awaiting display. DF also owns "More" and dismissal.
        df.global.world.status.temp_flag.adv_handle_announcements=true
    end
end

function show(text)
    if not text or text=='' or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return end
    local actor=dfhack.world.getAdventurer()
    if not actor then return end
    local flags=df.announcement_flags:new()
    flags.A_DISPLAY=true
    local idx=dfhack.gui.makeAnnouncement(df.announcement_type.REGULAR_CONVERSATION,flags,actor.pos,text,COLOR_YELLOW,true)
    flags:delete()
    if idx and idx>=0 then present() end
end

function notify(adv,text)
    local flags=df.announcement_flags:new()
    flags.A_DISPLAY=true
    local idx=dfhack.gui.makeAnnouncement(df.announcement_type.REGULAR_CONVERSATION,flags,
        adv.pos,dfhack.utf2df(text),COLOR_WHITE,false)
    flags:delete()
    return idx and idx>=0
end

function completion(adv,record,text)
    if adv and record and record.completion_notice=='pending' and dfhack.isMapLoaded()
            and notify(adv,(record.completion_text or text):format(record.label or record.name)) then
        record.completion_notice='sent'
        return true
    end
    return false
end

