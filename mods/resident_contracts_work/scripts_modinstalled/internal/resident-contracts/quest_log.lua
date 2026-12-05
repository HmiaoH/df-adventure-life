--@ module=true
local overlay=require('plugins.overlay')
local gui=require('gui')
local widgets=require('gui.widgets')
local components=reqscript('internal/resident-contracts/components')
local interaction=components.enabled('interaction')
local requests=interaction and reqscript('internal/resident-contracts/quests')
local tracker=reqscript('internal/resident-contracts/tracker')
local outliner=reqscript('internal/resident-contracts/journal_outliner')
local markers=reqscript('internal/resident-contracts/map_markers')
local npc_journal=interaction and reqscript('internal/resident-contracts/npc_journal')
local journal_events=interaction and reqscript('internal/resident-contracts/journal_events')
local learning=interaction and components.enabled('arts') and reqscript('internal/resident-contracts/learning')
local lessons=interaction and reqscript('internal/resident-contracts/skill_lessons')

local function as_df(text)
    return dfhack.utf2df(text)
end

local function entry_index(row)
    -- Real entries always have an agreement or squad order. The numbered
    -- full name also allows the overlay to recognize its rows after a reload.
    if row.ag or row.sq or row.so then return end
    return tonumber(row.list_name:match('^Resident request #(%d+): '))
end

local function study_id(row)
    if not (row.ag or row.sq or row.so) then
        return row.list_name:match('^Study %[(.-)%] ') or row.list_name:match('^Resident arrangement %[(.-)%] ')
    end
end

local function detach(log,row)
    local selected=log.selected>=0 and log.agreement_entry[log.selected]
    for _,list in ipairs({log.agreement_entry,log.value_agreement_entry,log.base_agreement_entry}) do
        for i=#list-1,0,-1 do if list[i]==row then list:erase(i);break end end
    end
    if selected and selected~=row then
        for i,candidate in ipairs(log.agreement_entry) do
            if candidate==selected then log.selected=i;break end
        end
    end
    if log.selected>=#log.agreement_entry then log.selected=#log.agreement_entry-1 end
    row:delete()
end

local function study_entries(book,contracts)
    local main=reqscript('resident-contracts')
    local adv=dfhack.world.getAdventurer()
    if not adv then
        local _,owner=main.current_book()
        adv={hist_figure_id=owner or -1}
    end
    local entries=npc_journal and npc_journal.entries(adv.hist_figure_id,contracts) or {}
    for _,entry in ipairs(learning and learning.journal(book,adv) or {}) do
        if (not not entry.agreement)==contracts then entries[#entries+1]=entry end
    end
    if contracts then
        for _,entry in ipairs(lessons and lessons.journal(adv.hist_figure_id) or {}) do entries[#entries+1]=entry end
        main.visit_hooks('journal_rows',function(handler)
            for _,entry in ipairs(handler(book,adv) or {}) do
                local copy={}
                for key,value in pairs(entry) do copy[key]=value end
                copy.id='arrangement/'..tostring(entry.id)
                copy.arrangement=true
                entries[#entries+1]=copy
            end
        end)
    end
    return entries
end

local function study_rows(log,book)
    local attached,by_id={},{}
    for _,row in ipairs(log.base_agreement_entry) do
        local id=study_id(row)
        if id then attached[id]=row end
    end
    local entries=study_entries(book,true)
    for _,entry in ipairs(entries) do
        local id=tostring(entry.id)
        by_id[id]=entry
        local row=attached[id] or df.agreement_entryst:new()
        local caption=as_df(entry.title)
        local prefix=entry.arrangement and 'Resident arrangement [' or 'Study ['
        row.list_name,row.simple_list_name,row.p_list_name=prefix..id..'] '..caption,caption,caption
        local at=tracker.site_place(entry.site)
        row.ax,row.ay=at and at.x or -1,at and at.y or -1
        if not attached[id] then
            log.base_agreement_entry:insert('#',row)
            log.value_agreement_entry:insert('#',row)
            if log.filter_str=='' or caption:lower():find(log.filter_str:lower(),1,true) then
                log.agreement_entry:insert('#',row)
            end
        end
    end
    for id,row in pairs(attached) do
        if id:match('^arrangement/') and not by_id[id] then detach(log,row) end
    end
    if log.selected<0 and #log.agreement_entry>0 then log.selected=0 end
    return by_id
end

local function reorder_rows(log,pinned)
    local selected=log.selected>=0 and log.agreement_entry[log.selected]
    for _,list in ipairs({log.base_agreement_entry,log.value_agreement_entry,log.agreement_entry}) do
        local rows,first={},nil
        for i=#list-1,0,-1 do
            local row=list[i]
            local index=entry_index(row)
            if index then
                list:erase(i)
                if row==pinned then first=row else rows[#rows+1]={index=index,row=row} end
            end
        end
        if first then list:insert(0,first) end
        table.sort(rows,function(a,b) return a.index<b.index end)
        for _,entry in ipairs(rows) do list:insert('#',entry.row) end
    end
    for i,row in ipairs(log.agreement_entry) do
        if row==selected then log.selected=i; break end
    end
    if pinned and selected==pinned then log.scroll_position_agreements=0 end
end

local accepted={supply=true,scout=true,patrol=true,hunt=true,trace=true,claim=true,other=true,recital=true,
    family_find=true,family_message=true,deliver=true,report=true,reported=true,done=true,lost=true,find=true,expired=true,
    escort=true,rescue=true,cancelled=true}

function active_pin(book)
    local pin=book and book.pinned
    local q=pin and pin.kind=='quest' and book.quests and book.quests[pin.index]
    if requests and q and accepted[q.state] and requests.is_active(q) then return pin,q end
end

local function rows_for(log,book,reorder)
    if not requests then return end
    local attached,native={},{}
    local first
    for _,r in ipairs(log.base_agreement_entry) do
        local index=entry_index(r)
        if index then attached[index]=r end
        if r.ag then native[r.ag.id]=true end
    end
    for i,q in ipairs(book.quests) do
        local native_id=q.journey and q.journey.native
        if native_id and native[native_id] then
            if attached[i] then detach(log,attached[i]) end
        elseif accepted[q.state] then
            local d=requests.describe(q)
            local full=as_df(('Resident request #%d: %s'):format(i,d.title))
            local short=as_df(d.title)
            local caption=short
            if q.journey or q.state=='report' or q.state=='claim' or q.state=='reported' or q.state=='done' or
                    q.state=='other' or q.state=='lost' then
                caption=as_df(d.status..' - '..d.title)
            end
            local r=attached[i]
            if not r then
                r=df.agreement_entryst:new()
                r.list_name,r.simple_list_name,r.p_list_name=full,short,caption
                -- The base container owns the screen-only row. Filter/value and
                -- displayed vectors reference it, exactly as they do vanilla rows.
                log.base_agreement_entry:insert('#',r)
                log.value_agreement_entry:insert('#',r)
                if log.filter_str=='' or caption:lower():find(log.filter_str:lower(),1,true) then
                    log.agreement_entry:insert('#',r)
                end
            elseif r.p_list_name~=caption then
                r.list_name,r.simple_list_name,r.p_list_name=full,short,caption
            end
            local location=tracker.is_pinned(book,'quest',i) and book.pinned.location or tracker.preferred_location(q)
            local target=tracker.place('quest',q,location)
            r.ax,r.ay=target and target.x or -1,target and target.y or -1
            if tracker.is_pinned(book,'quest',i) then first=r end
        end
    end
    if reorder or (first and log.base_agreement_entry[0]~=first) then reorder_rows(log,first) end
    if log.selected<0 and #log.agreement_entry>0 then log.selected=0 end
end

-- Build a real DFHack prose widget per line so the optional DFCN extension
-- can translate the same native English detail without substituting sprites.
local function line(id,top,h,action)
    local panel=widgets.Panel{view_id=id,frame={l=1,r=1,t=top,h=h},
        subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=h},auto_height=false,
            text_pen=action and COLOR_LIGHTCYAN or COLOR_WHITE,text_to_wrap=''}}}
    panel.top=top
    return panel
end
local function set_line(panel,text)
    local label=panel.subviews.rc_text
    if label.text_to_wrap==text then return end
    label.text_to_wrap=text
    if label.frame_parent_rect then label:updateLayout() end
end

-- This release does not interpose the adventure log's render/feed in
-- plugins.overlay. Enroll via the supported hotspot update hook. The
-- transparent child renders the native parent and forwards ordinary input.
local NativeLogLayer=defclass(nil,gui.Screen)
NativeLogLayer.ATTRS{focus_path='resident-contracts/agreements',book=DEFAULT_NIL,journal=DEFAULT_NIL,request_index=DEFAULT_NIL}
function NativeLogLayer:init()
    self.row_labels={}
    self.last_pin=self.book.pinned
    self.selected_quest=self.request_index
    self.expanded=self.request_index~=nil
    self:addviews{
        widgets.Panel{view_id='row_layer',frame={l=0,t=0,r=0,b=0}},
        widgets.Window{view_id='detail',frame_title='Resident Contracts',frame={l=61,t=8,w=54,h=20},
            visible=false, draggable=false,frame_inset=0,subviews={
                line('title',0,1),line('status',1,1),line('expand',2,1,true),
                line('objective',3,2),line('reason',5,3),line('terms',8,2),line('issuer',10,2),
                line('destination',12,2,true),line('pin_destination',14,1,true),
                line('origin',15,2,true),line('pin_origin',17,1,true),
            }},
    }
    local detail=self.subviews.detail
    for i=1,4 do detail:addviews{line('study'..i,3+(i-1)*3,3)} end
    detail:addviews{line('study_prev',15,1,true),line('study_next',16,1,true),line('study_place',17,1,true),line('withdraw',15,1,true)}
    detail:addviews{line('study_collect',16,1,true),line('study_pin',17,1,true)}
    detail.subviews.study_prev.frame.w,detail.subviews.study_prev.frame.r=17,nil
    detail.subviews.withdraw.frame.l=20
    detail.subviews.study_collect.frame.l=20
    detail.subviews.study_pin.frame.l=20
    self:addviews{markers.Layer{journal=self.journal,blocked=detail}}
end
function NativeLogLayer:preUpdateLayout(parent)
    self.subviews.detail.frame=tracker.detail_frame(parent.width,parent.height)
    if self.in_events then
        local frame=self.subviews.detail.frame
        frame.w=math.max(frame.w,math.min(86,parent.width-frame.l-2))
    end
    for _,line in ipairs(self.subviews.detail.subviews) do line.frame.t=line.top end
    if not self.expanded then
        local frame=self.subviews.detail.frame
        frame.h=5
        if parent.width<106 then frame.t=math.max(8,parent.height-7) end
    end
end
function NativeLogLayer:selection(log)
    if log.selected<0 or log.selected>=#log.agreement_entry then return end
    local row=log.agreement_entry[log.selected]
    local i=entry_index(row)
    if i and requests and self.book.quests then return i,self.book.quests[i] end
    local id=study_id(row)
    if id then return id,nil,self.studies and self.studies[id] end
end
function NativeLogLayer:select_location(log,index,record,location)
    local target=tracker.place('quest',record,location)
    if not target then return end
    self.preview_index,self.preview_location=index,location
    tracker.center_log(log,target)
end
function NativeLogLayer:toggle_pin(log,index,location)
    if not tracker.toggle(self.book,'quest',index,location) then return end
    if self.book.pinned then self:select_location(log,index,self.book.quests[index],location) end
    reqscript('resident-contracts').save()
    rows_for(log,self.book,true)
    self.last_pin=self.book.pinned
    self.row_stamp=nil
end
local function current_request(raw,list,book)
    local title,displayed=outliner.journal_position(raw,#list)
    if not title then return end
    local row=list[displayed]
    if not row or row.p_list_name:sub(1,#title)~=title then return end
    local index=entry_index(row)
    local request=index and book.quests and book.quests[index]
    if request then return request,index end
end

local function empty_row(y,width)
    for x=1,width do
        local tile=dfhack.screen.readTile(x,y)
        if not tile or (tile.ch and tile.ch>32) then return false end
    end
    return true
end

-- DF lays out all entries. Our labels only cover their painted title bytes
-- and the space DF leaves below a resident request in the multi-line view.
function NativeLogLayer:refresh_rows(log,events)
    local w,h=self:getWindowSize()
    local list=events and log.adventure_log_event or log.agreement_entry
    local scroll=events and log.scroll_position_events or log.scroll_position_agreements
    local stamp=table.concat({w,h,log.mode,log.selected,scroll,#list,log.filter_str,log.expand_text and 1 or 0},'/')
    if self.row_stamp==stamp and dfhack.getTickCount()-(self.row_scan or 0)<700 then return end
    self.row_stamp,self.row_scan=stamp,dfhack.getTickCount()
    for _,view in ipairs(self.row_labels) do view.visible=false end
    local shown=0
    local cap=math.min(58,w-2)
    if cap<10 then return end
    local titles={}
    for _,r in ipairs(list) do
        if events then
            local _,id=r:sizeof()
            if self.events[id] then
                local title=r.p_list_name
                if titles[title]==nil then titles[title]={text=r.summary,height=#r.p_list_box.text}
                else titles[title]=false end
            end
        elseif entry_index(r) or study_id(r) then titles[r.p_list_name]=true end
    end
    for y=2,h-4 do
        local first=dfhack.screen.readTile(1,y)
        if first and first.ch and first.ch>32 and first.ch<256 then
            local bytes={}
            for x=1,cap do
                local pen=dfhack.screen.readTile(x,y)
                bytes[#bytes+1]=string.char(pen and pen.ch and pen.ch>0 and pen.ch<256 and pen.ch or 32)
            end
            local raw=table.concat(bytes)
            local title=raw:match('^(.-)%s+%d+/%d+') or raw:match('^(.-)%s*$')
            local entry=titles[title]
            local request,index
            if not events and not log.expand_text then request,index=current_request(raw,list,self.book) end
            local show_title=entry and #title<=cap-4
            if show_title or request then
                shown=shown+1
                local row=self.row_labels[shown]
                if not row then
                    row=widgets.Window{frame_title='Resident Contracts',frame_style=false,frame_background=false,
                        frame_inset=0,draggable=false,frame={l=1,t=y,w=cap,h=1},
                        subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=1},auto_height=false}}}
                    for i=1,3 do
                        local body=line('summary'..i,i,1)
                        body.frame.l,body.frame.r=0,0
                        row:addviews{body}
                    end
                    self.subviews.row_layer:addviews{row}
                    self.row_labels[shown]=row
                end
                row.visible=true
                row.frame.t=y
                local label=row.subviews.rc_text
                local height=events and entry.height or 1
                local width=math.min(cap,events and 47 or #title+4)
                row.frame.w,row.frame.h=width,height
                label.visible=not not show_title
                label.frame.r,label.frame.w,label.frame.h=nil,width,height
                label.text_pen=dfhack.pen.parse{fg=first.fg,bg=first.bg,bold=first.bold}
                label.text_to_wrap=events and entry.text or title
                local lines={}
                local body_width=math.min(cap,47)
                if request then
                    local location=tracker.is_pinned(self.book,'quest',index) and self.book.pinned.location
                        or tracker.preferred_location(request)
                    lines=tracker.summary_lines(request,location)
                    row.frame.w=math.max(width,body_width)
                end
                for i=1,3 do
                    local body=row.subviews['summary'..i]
                    body.visible=lines[i]~=nil and y+i<h-3 and empty_row(y+i,body_width)
                    if body.visible then
                        body.frame.w,body.frame.r=body_width,nil
                        set_line(body,lines[i])
                        body.subviews.rc_text.text_pen=dfhack.pen.parse{fg=COLOR_GREY,bg=first.bg,keep_lower=true}
                        row.frame.h=1+i
                    end
                end
                row:updateLayout(self.subviews.row_layer.frame_body)
            end
        end
    end
end
local function show_agreements(log,book)
    return log.mode==df.adventure_log_mode.AGREEMENTS
end

local function show_events(log)
    return journal_events and log.mode==df.adventure_log_mode.EVENTS
end

local function needs_layer(log,book)
    return not dfhack.screen.isDismissed(log) and not log.entering_filter and
        (show_agreements(log,book) or show_events(log) or log.map_display.hide_map==0)
end

function NativeLogLayer:onRender()
    local log=self._native.parent
    if not needs_layer(log,self.book) then self:dismiss();return end
    local agreements=show_agreements(log,self.book)
    local now=dfhack.getTickCount()
    if agreements and (not self.agreements or self.last_pin~=self.book.pinned or now-(self.agreement_scan or 0)>=700) then
        local reorder=not self.agreements or self.last_pin~=self.book.pinned
        self.studies=study_rows(log,self.book)
        rows_for(log,self.book,reorder)
        self.last_pin,self.agreement_scan=self.book.pinned,now
        self.row_stamp=nil
    end
    self.agreements=agreements
    local events=show_events(log)
    if events~=self.in_events then
        if events then self.events=journal_events.attach(log,study_entries(self.book,false)) end
        self.in_events=events
        self:updateLayout()
    end
    local i,q,study,event
    if agreements then i,q,study=self:selection(log) end
    if events then
        event=journal_events.selected(log,self.events)
        if event then i,study='event/'..event.entry.id,event.entry end
    end
    if i~=self.selected_quest then
        self.selected_quest=i
        self.study_page,self.confirm_withdraw,self.action_message=1,nil,nil
        if self.expanded then self.expanded=false; self:updateLayout() end
    end
    if study then log.expand_text=false end
    self:renderParent()
    if agreements or events then
        self:refresh_rows(log,events)
    else
        for _,view in ipairs(self.row_labels) do view.visible=false end
    end
    local pane=self.subviews.detail
    pane.visible=q~=nil or study~=nil
    for _,id in ipairs{'study1','study2','study3','study4','withdraw','study_prev','study_next','study_place','study_collect','study_pin'} do
        pane.subviews[id].visible=false
    end
    if study then
        for _,id in ipairs{'objective','reason','terms','issuer','destination','pin_destination','origin','pin_origin'} do
            pane.subviews[id].visible=false
        end
        set_line(pane.subviews.title,as_df(study.title))
        set_line(pane.subviews.status,as_df(self.action_message or study.status))
        set_line(pane.subviews.expand,self.expanded and 'Collapse details' or 'Expand details')
        if self.expanded then
            local start=4*(self.study_page-1)
            for n=1,4 do
                local panel=pane.subviews['study'..n]
                local text=study.lines[start+n]
                panel.visible=text~=nil
                if text then set_line(panel,as_df(text)) end
            end
            local views=pane.subviews
            views.study_prev.visible=start>0
            views.study_next.visible=start+4<#study.lines
            views.withdraw.visible=study.withdraw~=nil or study.action~=nil
            local actions={pact='End apprenticeship',encore='Decline invitation'}
            local label=study.withdraw and actions[study.withdraw.kind] or 'Withdraw from lesson'
            if study.action then label=self.confirm_withdraw and 'Confirm' or study.action.label
            elseif self.confirm_withdraw then label='Confirm withdrawal' end
            set_line(views.withdraw,as_df(label))
            set_line(views.study_prev,'Previous notes')
            set_line(views.study_next,'Next notes')
            views.study_collect.visible=study.collect~=nil
            if study.collect then set_line(views.study_collect,as_df(study.collect.label)) end
            views.study_pin.visible=study.pin~=nil
            if study.pin then set_line(views.study_pin,as_df(study.pin.label)) end
            local at=study.place or event and event.place or not event and tracker.site_place(study.site)
            views.study_place.visible=at~=nil
            if at then
                local width=study.pin and 17 or nil
                if views.study_place.frame.w~=width then
                    views.study_place.frame.w=width
                    views.study_place.frame.r=not width and 1 or nil
                    views.study_place:updateLayout(pane.frame_body)
                end
                set_line(views.study_place,as_df('Location on map: '..dfhack.df2utf(at.name)))
            end
        end
    end
    if q then
        local d=requests.describe(q)
        set_line(pane.subviews.title,as_df(d.title))
        set_line(pane.subviews.status,as_df(d.status))
        set_line(pane.subviews.expand,self.expanded and 'Collapse details' or 'Expand details')
        pane.subviews.objective.visible=self.expanded
        pane.subviews.reason.visible=self.expanded
        pane.subviews.terms.visible=self.expanded and d.reward_terms~=nil
        pane.subviews.issuer.visible=self.expanded
        if self.expanded then
            set_line(pane.subviews.objective,as_df(d.objective))
            set_line(pane.subviews.reason,as_df(d.reason))
            set_line(pane.subviews.terms,as_df(d.reward_terms or ''))
            set_line(pane.subviews.issuer,as_df('Issued by: '..d.issuer))
        end
        for _,location in ipairs{'destination','origin'} do
            local target=self.expanded and tracker.place('quest',q,location)
            local map,pin=pane.subviews[location],pane.subviews['pin_'..location]
            map.visible,pin.visible=not not target,not not target
            if target then
                local label=location=='destination' and 'Destination on map: ' or 'Accepted at: '
                local pinned=tracker.is_pinned(self.book,'quest',i,location)
                local toggle=location=='destination' and (pinned and 'Unpin destination' or 'Pin destination')
                    or (pinned and 'Unpin acceptance location' or 'Pin acceptance location')
                set_line(map,label..target.name)
                set_line(pin,toggle)
            end
        end
    end
    NativeLogLayer.super.onRender(self)
end
function NativeLogLayer:toggle_details()
    self.confirm_withdraw,self.action_message=nil,nil
    self.expanded=not self.expanded
    self:updateLayout()
end
function NativeLogLayer:onInput(keys)
    local log=self._native.parent
    local i,q,study,event
    if show_agreements(log,self.book) then i,q,study=self:selection(log) end
    if show_events(log) then
        event=journal_events.selected(log,self.events)
        study=event and event.entry
    end
    local pane=self.subviews.detail
    if study then
        local click=keys._MOUSE_L and pane:getMouseFramePos()
        if keys.SELECT then self:toggle_details();return true end
        if click and pane.subviews.expand:getMouseFramePos() then self:toggle_details();return true end
        if self.expanded then
            local action
            if study.pin and (keys.A_LOG_PIN or click and pane.subviews.study_pin:getMouseFramePos()) then
                action=study.pin
            elseif study.collect and (keys.CUSTOM_SHIFT_C or click and pane.subviews.study_collect:getMouseFramePos()) then
                action=study.collect
            elseif study.action and (keys.CUSTOM_SHIFT_W or click and pane.subviews.withdraw:getMouseFramePos()) then
                if not self.confirm_withdraw then self.confirm_withdraw=study.action.label;return true end
                if self.confirm_withdraw==study.action.label then action=study.action end
                self.confirm_withdraw=nil
            end
            if action then
                local ok,err=pcall(action.apply)
                self.action_message=not ok and (tostring(err):match(':%d+: (.+)$') or tostring(err)) or nil
                self.confirm_withdraw=nil
                self.studies=study_rows(log,self.book)
                return true
            end
            if study.withdraw and (keys.CUSTOM_SHIFT_W or click and pane.subviews.withdraw:getMouseFramePos()) then
                if self.confirm_withdraw then
                    if learning and learning.withdraw(self.book,study.withdraw) then
                        reqscript('resident-contracts').save()
                        self.studies=study_rows(log,self.book)
                    end
                    self.confirm_withdraw=nil
                    self.study_page=1
                else self.confirm_withdraw=true end
                return true
            end
            for _,step in ipairs{{'study_prev',-1,'CURSOR_LEFT'},{'study_next',1,'CURSOR_RIGHT'}} do
                local button=pane.subviews[step[1]]
                if button.visible and (keys[step[3]] or click and button:getMouseFramePos()) then
                    self.study_page=self.study_page+step[2];return true
                end
            end
        end
        if keys.A_LOG_ZOOM_SELECTED or click and pane.subviews.study_place.visible and pane.subviews.study_place:getMouseFramePos() then
            local at=study.place or event and event.place or not event and tracker.site_place(study.site)
            if at then tracker.center_log(log,at) end
            return true
        end
        if click then return true end
    end
    if q then
        local location=self.preview_index==i and self.preview_location or
            (tracker.is_pinned(self.book,'quest',i) and self.book.pinned.location) or tracker.preferred_location(q)
        if keys.A_LOG_PIN then self:toggle_pin(log,i,location); return true end
        if keys.A_LOG_ZOOM_SELECTED then self:select_location(log,i,q,location); return true end
        if keys.SELECT then self:toggle_details(); return true end
        if keys._MOUSE_L and pane:getMouseFramePos() then
            if pane.subviews.expand:getMouseFramePos() then
                self:toggle_details()
            elseif self.expanded then
                for _,loc in ipairs{'destination','origin'} do
                    local map,pin=pane.subviews[loc],pane.subviews['pin_'..loc]
                    if map.visible and map:getMouseFramePos() then self:select_location(log,i,q,loc); break end
                    if pin.visible and pin:getMouseFramePos() then self:toggle_pin(log,i,loc); break end
                end
            end
            return true
        end
    end
    local x,y=dfhack.screen.getMousePos()
    local _,height=dfhack.screen.getWindowSize()
    local prior=log.selected
    self:sendInputToParent(keys)
    if show_events(log) and keys._MOUSE_L and x and y and x>=1 and x<=50 and y>=2 and y<height-3 then
        local selected=journal_events.selected(log,self.events)
        if selected and (prior~=log.selected or not self.expanded) then
            self.selected_quest='event/'..selected.entry.id
            self.study_page=1
            self.expanded=true
            self:updateLayout()
        end
    end
    if not needs_layer(log,self.book) then self:dismiss() end
    return true
end

Agreements=defclass(Agreements,overlay.OverlayWidget)
Agreements.ATTRS{desc='Resident agreements and accounts in the native adventure log',default_enabled=true,
    hotspot=true,viewscreens={},frame={w=0,h=0},overlay_onupdate_max_freq_seconds=0.12}
function Agreements:overlay_onupdate()
    if not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() then return end
    local log=dfhack.gui.getCurViewscreen(true)
    if not log or not df.viewscreen_adventure_logst:is_instance(log) then return end
    local main=reqscript('resident-contracts')
    local book=main.current_book()
    if book and needs_layer(log,book) then
        NativeLogLayer{book=book,journal=log}:show(log)
    end
end

function open_arrangement(book,id)
    local log=dfhack.gui.getViewscreenByType(df.viewscreen_adventure_logst,0)
    if not log then
        local dungeon=dfhack.gui.getViewscreenByType(df.viewscreen_dungeonmodest,0)
        if not dungeon then return end
        gui.simulateInput(dungeon,'A_LOG')
        log=dfhack.gui.getViewscreenByType(df.viewscreen_adventure_logst,0)
    end
    if not log then return end
    if log.mode~=df.adventure_log_mode.AGREEMENTS then gui.simulateInput(log,'A_LOG_AGREEMENTS') end
    study_rows(log,book)
    for index,row in ipairs(log.agreement_entry) do
        if study_id(row)==id then
            log.selected,log.scroll_position_agreements=index,math.max(0,index-1)
            break
        end
    end
    return true
end

function open_pinned_request(book,index)
    local pin,q=active_pin(book)
    if not pin or pin.index~=index then return end
    local dungeon=dfhack.gui.getViewscreenByType(df.viewscreen_dungeonmodest,0)
    if not dungeon then return end
    gui.simulateInput(dungeon,'A_LOG')
    local log=dfhack.gui.getViewscreenByType(df.viewscreen_adventure_logst,0)
    if not log then return end
    if log.mode~=df.adventure_log_mode.AGREEMENTS then gui.simulateInput(log,'A_LOG_AGREEMENTS') end
    rows_for(log,book,true)
    for i,row in ipairs(log.agreement_entry) do
        if entry_index(row)==index then
            log.selected,log.scroll_position_agreements=i,0
            local target=tracker.place('quest',q,pin.location)
            if target then tracker.center_log(log,target) end
            NativeLogLayer{book=book,journal=log,request_index=index}:show(log)
            break
        end
    end
    return true
end
