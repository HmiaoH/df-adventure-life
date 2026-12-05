-- Read the world's musical forms and the rhythm vocabulary of the form's culture.
--@ module=true
local function words(token)
    return token and token:gsub('(%l)(%u)','%1 %2'):lower() or ''
end

function passage_caption(p)
    return words(df.musical_form_passage_type[p.type])
end

function passage_name(p,i)
    return ('Passage %d: %s'):format(i+1,passage_caption(p))
end

local function rhythm_name(id,sub,pattern)
    local r=id>=0 and df.rhythm.find(id)
    if not r then return end
    local part=sub>=0 and sub<#r.sub_rhythms and r.sub_rhythms[sub]
    if part then return dfhack.df2utf(part.name) end
    part=pattern>=0 and pattern<#r.patterns and r.patterns[pattern]
    if not part then return end
    local beats={}
    for _,bar in ipairs(part.bars) do beats[#beats+1]=tostring(bar.length) end
    local name=dfhack.df2utf(part.name)
    if #beats>0 then return ('%s (%s beats)'):format(name,table.concat(beats,'+')) end
    return name
end

local function rhythm_caption(form)
    return rhythm_name(form.rhythm_id,form.sub_rhythm,form.rhythm_pattern)
end

function passage_details(p,i)
    local lines={passage_name(p,i)}
    local local_rhythm=rhythm_caption(p)
    if local_rhythm then lines[#lines+1]=('Rhythm: %s'):format(local_rhythm) end
    if p.tempo_style and p.tempo_style>=0 then
        lines[#lines+1]=('Passage %d tempo: %s'):format(i+1,words(df.musical_form_style[p.tempo_style]))
    end
    for j,voice in ipairs(p.instruments or {}) do
        local role=j<#p.components and p.components[j]
        if role and role>=0 and voice>=0 then
            lines[#lines+1]=('Voice %d: %s'):format(voice+1,words(df.musical_form_passage_component_type[role]))
        end
    end
    return lines
end

function play_group(part,min_number,max_number)
    local members={}
    for j=0,math.min(#part.passage_index,part.passage_num)-1 do
        members[#members+1]=tostring(part.passage_index[j]+1)
    end
    return ('Play %s, %d to %d times'):format(table.concat(members,' / '),
        min_number or part.min_number,max_number or part.max_number)
end

function voice_rows(form)
    local lines={}
    for i,voice in ipairs(form.instruments) do
        local subtype=voice.instrument_subtype
        local instrument=subtype and subtype>=0 and dfhack.items
            and dfhack.items.getSubtypeDef(df.item_type.INSTRUMENT,subtype)
        local roles={}
        if instrument then roles[#roles+1]=dfhack.df2utf(instrument.name) end
        local substitutions=voice.substitutions
        if substitutions then
            if substitutions.singer then roles[#roles+1]='singing' end
            if substitutions.speaker then roles[#roles+1]='speech' end
            if substitutions.chanter then roles[#roles+1]='chanting' end
        end
        if #roles==0 and subtype==-1 then roles[1]='vocal part' end
        if #roles>0 then
            lines[#lines+1]={text=('Voice %d: %s, %d to %d performers'):format(i+1,table.concat(roles,' / '),
                voice.minimum_required,voice.maximum_permitted),instrument=instrument and subtype}
        end
    end
    return lines
end

function voices(form)
    local lines={('Voices: %d'):format(#form.instruments)}
    for _,voice in ipairs(voice_rows(form)) do lines[#lines+1]=voice.text end
    return lines
end

function summary(_,form)
    return ('%d passages, %d voices'):format(#form.passages,#form.instruments)
end

function describe(_,form)
    local lines={}
    local name=rhythm_caption(form)
    if name then lines[#lines+1]=('Rhythm: %s'):format(name) end
    if form.tempo_style>=0 then lines[#lines+1]=('Tempo: %s'):format(words(df.musical_form_style[form.tempo_style])) end
    if df.musical_form_purpose and form.purpose and form.purpose>=0 then
        lines[#lines+1]=('Purpose: %s'):format(words(df.musical_form_purpose[form.purpose]))
    end
    lines[#lines+1]=form.features.Syncopate and 'Rhythmic accent: syncopation' or 'Rhythmic accent: no added syncopation'
    for _,line in ipairs(voices(form)) do lines[#lines+1]=line end
    for i,p in ipairs(form.passages) do
        for _,line in ipairs(passage_details(p,i)) do lines[#lines+1]=line end
    end
    for _,part in ipairs(form.play_order) do lines[#lines+1]=play_group(part) end
    return lines
end

local function group(groups,key,label,current,value)
    local g={key=key,label=label,current_label=current,current_value=value,
        options={{label='Use the original form',value='native'}}}
    groups[#groups+1]=g
    return g.options
end

local function tempos(options)
    for _,tempo in ipairs{'FreeTempo','VerySlow','Slow','WalkingPace','ModeratelyPaced','ModeratelyFast','Fast',
            'VeryFast','ExtremelyFast'} do
        local value=df.musical_form_style[tempo]
        if value then options[#options+1]={label=words(tempo),value=value} end
    end
end

function settings(_,form)
    local groups={}
    tempos(group(groups,'tempo','Set the tempo',words(df.musical_form_style[form.tempo_style]),form.tempo_style))
    local rhythms,known={},{}
    local function add(id)
        if id<0 or known[id] then return end
        known[id]=true
        local r=df.rhythm.find(id)
        if not r then return end
        for i,v in ipairs(r.patterns) do
            if v.name~='' then rhythms[#rhythms+1]={value=('%d/-1/%d'):format(id,i),label=rhythm_name(id,-1,i)} end
        end
        for i,v in ipairs(r.sub_rhythms) do
            if v.name~='' then rhythms[#rhythms+1]={value=('%d/%d/-1'):format(id,i),label=rhythm_name(id,i,-1)} end
        end
    end
    add(form.rhythm_id)
    for _,p in ipairs(form.passages) do add(p.rhythm_id) end
    local e=df.historical_entity.find(form.originating_entity)
    if e then for _,id in ipairs(e.performed_rhythm_id) do add(id) end end
    local function rhythm(key,current)
        if #rhythms==0 then return end
        local ref=('%d/%d/%d'):format(current.rhythm_id,current.sub_rhythm,current.rhythm_pattern)
        local options=group(groups,key,'Choose the rhythmic pattern',rhythm_caption(current),ref)
        for _,option in ipairs(rhythms) do options[#options+1]=option end
    end
    rhythm('rhythm',form)
    local accent=group(groups,'syncopation','Set the rhythmic accent',
        form.features.Syncopate and 'Use syncopation' or 'Use straight accents',form.features.Syncopate and 1 or 0)
    accent[#accent+1]={label='Use syncopation',value=1}
    accent[#accent+1]={label='Use straight accents',value=0}
    local purposes=df.musical_form_purpose
    if purposes and form.purpose then
        local options=group(groups,'purpose','Purpose',words(purposes[form.purpose]),form.purpose)
        for _,token in ipairs{'Entertainment','Commemoration','Devotion','Military'} do
            if purposes[token] then
                local unavailable=token=='Devotion' and (not form.devotion_target or form.devotion_target<0)
                options[#options+1]={label=unavailable and 'Devotion requires a native devotion target.' or words(token),
                    value=purposes[token],disabled=unavailable}
            end
        end
    end
    for i,p in ipairs(form.passages) do
        tempos(group(groups,'tempo/'..i,('Set tempo for %s'):format(passage_name(p,i)),
            words(df.musical_form_style[p.tempo_style]),p.tempo_style))
        rhythm('rhythm/'..i,p)
    end
    for i,order in ipairs(form.play_order) do
        local options=group(groups,'repeats/'..i,('Repeats for passage group %d'):format(i+1),
            ('%d to %d times'):format(order.min_number,order.max_number),
            order.min_number==order.max_number and order.min_number or nil)
        for n=1,math.max(3,math.min(12,order.max_number)) do
            options[#options+1]={label=('Play %d times'):format(n),value=n}
        end
    end
    if #form.play_order>1 then
        local options=group(groups,'first_group','Playback order','Native passage order')
        for i=1,#form.play_order-1 do
            options[#options+1]={label=('Start with passage group %d'):format(i+1),value=i}
        end
    end
    return groups
end

function playback_order(form,changes)
    local count=#form.play_order
    local order,seen={},{}
    local override=changes.playback_order
    if override~=nil then
        if type(override)~='table' then return end
        for index,value in pairs(override) do
            if math.type(index)~='integer' or index<1 or index>count or math.type(value)~='integer'
                    or value<0 or value>=count or seen[value] then return end
            seen[value]=true
            order[index]=value
        end
        for i=1,count do if order[i]==nil then return end end
        return order
    end
    for i=0,count-1 do order[i+1]=i end
    local first=changes.first_group
    if first and first~='native' then
        if math.type(first)~='integer' or first<0 or first>=count then return end
        table.insert(order,1,table.remove(order,first+1))
    end
    return order
end

function apply(kind,form,changes)
    local allowed={}
    for _,g in ipairs(settings(kind,form)) do
        allowed[g.key]={}
        for _,o in ipairs(g.options) do if not o.disabled then allowed[g.key][o.value]=true end end
    end
    local order=playback_order(form,changes)
    if not order then return nil,'The form settings are no longer available.' end
    for key,v in pairs(changes) do
        if key~='playback_order' and (not allowed[key] or not allowed[key][v]) then
            return nil,'The form settings are no longer available.'
        end
    end
    for key,v in pairs(changes) do
        if v~='native' and key~='first_group' and key~='playback_order' then
            if key=='tempo' then form.tempo_style=v
            elseif key=='purpose' then form.purpose=v
            elseif key=='syncopation' then form.features.Syncopate=v==1
            elseif key=='rhythm' or key:match('^rhythm/') then
                local id,sub,pat=v:match('^(%d+)/(-?%d+)/(-?%d+)$')
                local passage=tonumber(key:match('%d+$'))
                local target=passage and form.passages[passage] or form
                target.rhythm_id,target.sub_rhythm,target.rhythm_pattern=tonumber(id),tonumber(sub),tonumber(pat)
            elseif key:match('^tempo/') then
                form.passages[tonumber(key:match('%d+$'))].tempo_style=v
            else
                local order=form.play_order[tonumber(key:match('%d+$'))]
                order.min_number,order.max_number=v,v
            end
        end
    end
    if changes.playback_order or changes.first_group and changes.first_group~='native' then
        local groups={}
        for i,index in ipairs(order) do groups[i]=form.play_order[index] end
        for i=#groups-1,0,-1 do form.play_order:erase(i) end
        for _,play in ipairs(groups) do form.play_order:insert('#',play) end
    end
    return true
end
