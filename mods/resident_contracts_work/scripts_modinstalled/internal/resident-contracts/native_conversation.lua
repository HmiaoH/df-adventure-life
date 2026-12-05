-- Native talk-choice display rows and reports shared by Adventure providers.
--@ module=true
local function native(s) return dfhack.utf2df(s) end
local function text_ref(s)
    local ref = df.new('string')
    ref.value = s
    return ref
end
function address(ref)
    local _, address = ref:sizeof()
    return address
end

local function speech_segments(message)
    local screen=dfhack.screen
    local columns=screen and screen.getWindowSize and screen.getWindowSize() or 100
    local width=math.max(24,math.min(80,columns-24))
    local segments={}
    while #message>width do
        local start=message:sub(1,width)
        local sentence=start:match('^.*[.!?]%s()')
        local space=start:match('^.*%s()')
        local split=sentence and sentence>width//2 and sentence or space or width+1
        segments[#segments+1]=message:sub(1,split-1)
        message=message:sub(split)
    end
    segments[#segments+1]=message
    return segments
end

function say(c, unit, text, player)
    local parts={}
    for _,part in ipairs(type(text)=='table' and text or {text}) do
        if part~='' then parts[#parts+1]=part end
    end
    if #parts==0 then return end
    local speaker = player and 'You' or
        dfhack.df2utf(dfhack.translation.translateName(dfhack.units.getVisibleName(unit),false))
    local message = native(speaker..': '..table.concat(parts,' '))
    local kind = df.announcement_type.REGULAR_CONVERSATION
    local idx = dfhack.gui.makeAnnouncement(kind, df.global.d_init.announcements.flags[kind],
        unit.pos, message, player and COLOR_LIGHTCYAN or COLOR_WHITE, false)
    if not idx or idx < 0 then return end
    local report = df.global.world.status.reports[idx]
    report.speaker_id = unit.id
    report.activity_id = c.conv_act.id
    report.activity_event_id = c.conv_actce.event_id
    -- DF paints long speeches as multiple fragments pointing to one report.
    -- Preserve that report and its identity for witnessed speech and quests.
    for i,part in ipairs(parts) do
        local fragment=(i==1 and speaker..': ' or '')..part..(i<#parts and ' ' or '')
        for _,segment in ipairs(speech_segments(native(fragment))) do
            local line = df.adv_announcementst:new()
            line.str, line.parent = segment, report
            c.adv_announcement:insert('#', line)
        end
    end
    return report.id or true
end

function tagged(row,owned)
    local action=owned[address(row)]
    return action and #row.title.text>0 and row.title.text[0].value==action.ink
end

function free_display(row)
    -- talk_choice belongs to the activity. Only its presentation is temporary.
    row.choice=nil
    for _,strings in ipairs({row.title.text,row.keywords}) do
        while #strings>0 do
            local value=strings[#strings-1]
            strings:erase(#strings-1)
            value:delete()
        end
    end
    row:delete()
end

function discard(c,owned)
    for i=#c.conv_choice_info-1,0,-1 do
        local row=c.conv_choice_info[i]
        if tagged(row,owned) then
            c.conv_choice_info:erase(i)
            free_display(row)
        end
    end
    for key in pairs(owned) do owned[key]=nil end
end

local function matches(unit,id,hfid)
    if id>=0 then return unit.id==id and (hfid<0 or hfid==unit.hist_figure_id) end
    return hfid>=0 and hfid==unit.hist_figure_id
end

function addressed(event,adv,eligible)
    if #eligible==0 then return end
    for i=#event.turns-1,0,-1 do
        local t=event.turns[i]
        if not matches(adv,t.speaker,t.speaker_hfid) then
            if #event.participants>2 then
                -- In a group, a remark to a third party does not nominate
                -- the speaker to take an order from the adventurer.
                local j=i-1
                while j>=0 and event.turns[j].speaker==t.speaker and event.turns[j].speaker_hfid==t.speaker_hfid do j=j-1 end
                if j<0 or not matches(adv,event.turns[j].speaker,event.turns[j].speaker_hfid) then return end
            end
            for _,u in ipairs(eligible) do
                if matches(u,t.speaker,t.speaker_hfid) then return u end
            end
            return -- the actual speaker can be a visitor or a companion
        end
    end
    -- At the greeting there may be no utterance yet. An unambiguous
    -- two-person event identifies the addressee even before they speak.
    if #eligible~=1 then return end
    for _,p in ipairs(event.participants) do
        if not matches(adv,p.unit_id,p.histfig_id) and not matches(eligible[1],p.unit_id,p.histfig_id) then return end
    end
    return eligible[1]
end

function partner(c,a)
    local people={}
    for _,part in ipairs(c.conv_actce.participants) do
        local hf=part.unit_id<0 and part.histfig_id>=0 and df.historical_figure.find(part.histfig_id)
        local u=part.unit_id==a.id and a or df.unit.find(hf and hf.unit_id or part.unit_id)
        if u and u.id~=a.id and not dfhack.units.isDead(u)
                and (part.histfig_id<0 or part.histfig_id==u.hist_figure_id) then
            people[#people+1]=u
        end
    end
    return addressed(c.conv_actce,a,people)
end
function base_row(originals)
    local fallback
    for _,row in ipairs(originals) do
        local t=row.choice and row.choice.type
        if t==df.talk_choice_type.Nevermind or t==df.talk_choice_type.ReturnToMain or
                t==df.talk_choice_type.ReturnToCurrent then return row end
        if t==df.talk_choice_type.FavorRequestDemandOrder then fallback=row end
    end
    return fallback
end

function only_hostilities(event,rows)
    local state,types=df.conversation_state_type,df.talk_choice_type
    if event.menu==state.RespondArmistice or event.menu==state.RespondDemandYield then return true end
    local choices=event.choices
    local native=choices and #choices>0
    local cease=false
    for _,row in ipairs(native and choices or rows) do
        local choice=native and row or row.choice
        local kind=choice and choice.type
        if kind and kind==types.CeaseHostilitiesRequest then
            cease=true
        elseif kind and kind~=types.DemandYield and kind~=types.Nevermind and kind~=types.Goodbye and
                kind~=types.ReturnToMain and kind~=types.ReturnToCurrent then
            return false
        end
    end
    return cease
end

function inject(c,base,rows,originals,owned)
    -- Native option shortcuts also refer to the original row ordinals.
    local start=#c.conv_choice_info
    local first_extension=math.min(1,start)
    for _,action in ipairs(rows) do
        local original=action.original or base
        if action.native_type then
            original=nil
            for _,candidate in ipairs(originals) do
                if candidate.choice and candidate.choice.type==action.native_type then original=candidate;break end
            end
        end
        if original then
            local row=df.adventure_conversation_choice_infost:new()
            row.choice=original.choice
            row.orig_index,row.ranking=original.orig_index,original.ranking
            if action.original then
                for _,ref in ipairs(original.title.text) do row.title.text:insert('#',text_ref(ref.value)) end
                for _,ref in ipairs(original.keywords) do row.keywords:insert('#',text_ref(ref.value)) end
                action.ink=row.title.text[0].value
            else
                action.ink=native(action.text)
                row.title.text:insert('#',text_ref(action.ink))
                for word in action.words:gmatch('%S+') do row.keywords:insert('#',text_ref(native(word))) end
            end
            local position=action.prominent and first_extension or start
            if action.before_type then
                for i,candidate in ipairs(c.conv_choice_info) do
                    if candidate.choice and candidate.choice.type==action.before_type and not tagged(candidate,owned) then
                        position=i
                        break
                    end
                end
            end
            c.conv_choice_info:insert(position,row)
            if action.prominent or position<first_extension then first_extension=first_extension+1 end
            start=start+1
            owned[address(row)]=action
        end
    end
end
-- The engine paints its shortcut and the (possibly clipped) English caption
-- into the DF text grid, including when DFCN translates that row on screen.
-- Hit-test the actual painted row, so filtering, scrolling and grid size follow DF.
function row_text(y,w)
    local chars={}
    for x=0,w-1 do
        local p=dfhack.screen.readTile(x,y)
        local ch=p and p.ch or 0
        chars[x+1]=string.char(ch>=32 and ch<=255 and ch or 32)
    end
    return table.concat(chars)
end

function barter_submit(b,keys)
    if not b or not b.open then return false end
    if not keys.A_BARTER_TRADE then
        if not keys._MOUSE_L then return false end
        local x,y=dfhack.screen.getMousePos()
        if not x or not y then return false end
        local w,h=dfhack.screen.getWindowSize()
        -- The native controls are on the same painted row. DFCN translates
        -- the rendered caption after DF writes these English cells. The
        -- actual button extends around the lettering, including its border.
        local hit=false
        for line_y=math.max(0,y-1),math.min(h-1,y+1) do
            local line=row_text(line_y,w)
            local start,stop=line:find('%f[%a]Trade%f[%A]')
            if not start and b.demand_only then start,stop=line:find('%f[%a]Demand%f[%A]') end
            if start and x>=start-3 and x<=stop+1 and
                    (b.demand_only or line:find('%f[%a]Show%f[%A]',stop)) then
                hit=true;break
            end
        end
        if not hit then return false end
    end
    return true
end

local function shortcut_key(keys,letter)
    local lower,upper=letter:lower(),letter:upper()
    return keys._STRING==lower:byte() or keys._STRING==upper:byte() or keys['CUSTOM_'..upper] or
        keys['OPTION'..(lower:byte()-96)]
end

function choosing(keys)
    if keys.SELECT then return true end
    for i=97,122 do if shortcut_key(keys,string.char(i)) then return true end end
    return false
end

local function identify(c,line,keys,mouse_x,owned,managed)
    for start,letter,at in line:gmatch('()%s([a-zA-Z])%s+()') do
        local ink=line:sub(at):match('^(.-)%s%s%s') or line:sub(at)
        ink=ink:match('^%s*(.-)%s*$'):gsub('%.%.%.$','')
        if #ink>0 then
            local selected,count=nil,0
            for _,action in pairs(owned) do
                if action.ink:sub(1,#ink):lower()==ink:lower() or ink:sub(1,#action.ink):lower()==action.ink:lower() then
                    selected,count=action,count+1
                end
            end
            local managed_shortcut=managed and line:sub(1,start):match('^[%s%p]*$')
            if count>1 or (count==0 and managed_shortcut) then
                -- Filtered and scrolled child menus contain only managed rows.
                -- Their native shortcut still identifies a clipped or localized caption.
                local i=letter:lower():byte()-97
                i=i+(c.choice_scroll_position or 0)
                if i>=0 and i<#c.conv_choice_info then
                    local candidate=owned[address(c.conv_choice_info[i])]
                    if candidate and (count==0 or candidate.ink:sub(1,#ink):lower()==ink:lower()) then
                        selected,count=candidate,1
                    end
                end
            end
            local hit=mouse_x and mouse_x>=start-2 and mouse_x<=at+#ink+4 or not mouse_x and shortcut_key(keys,letter)
            if hit and count==1 then return selected,true end
            if hit and managed_shortcut then return nil,true end
        end
    end
end
function action_at_input(c,keys,owned,managed)
    local w,h=dfhack.screen.getWindowSize()
    if keys._MOUSE_L then
        local x,y=dfhack.screen.getMousePos()
        if not x or not y then return false end
        local line=row_text(y,w)
        local action,hit=identify(c,line,keys,x,owned,managed)
        if hit then return action,hit end
        if y>0 and line:find('Keywords:',1,true) then
            return identify(c,row_text(y-1,w),keys,x,owned,managed)
        end
    else
        if not choosing(keys) then return false end
        for y=0,h-1 do
            local action=identify(c,row_text(y,w),keys,nil,owned,managed)
            if action then return action end
        end
    end
end
