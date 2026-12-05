-- Native verse and choreography rules. Edit only fields on a derived form.
--@ module=true
local function words(enum,value)
    local name=enum[value]
    if not name or value<0 then return end
    return name:gsub('(%l)(%u)','%1 %2'):gsub('(%s)(%u)',function(space,letter)
        return space..letter:lower()
    end)
end

local function pattern(value)
    if value and value>=0 then return df.poetic_form_pattern[value] end
end

local function pause_name(value)
    if df.poetic_form_caesura_position and value then return words(df.poetic_form_caesura_position,value) end
end

local function enum_values(enum,values)
    for i=0,enum and enum._last_item or -1 do if enum[i] then values[i]=true end end
end

local function entry(vector,index)
    if index>=0 and index<#vector then return vector[index] end
end

local function meter_label(feet,stress)
    if stress and feet>0 then return ('%d feet with pattern %s'):format(feet,stress) end
    if stress then return ('Pattern %s'):format(stress) end
    if feet>0 then return ('%d syllables'):format(feet) end
end

local step_types={SquareStep=true,CircularStep=true,TriangleStep=true,FigureEightStep=true,
    StraightWalk=true,CurvedWalk=true,Turn=true}

function stanza_caption(part)
    if part.count_min>0 and part.count_min==part.count_max then return ('Stanzas: %d'):format(part.count_min) end
    if part.count_min>0 and part.count_max>part.count_min then
        return ('Stanzas: %d to %d'):format(part.count_min,part.count_max)
    end
end

function poetic_part_details(part,n)
    local lines={}
    if part.size>0 then lines[#lines+1]=('Lines per stanza in part %d: %d'):format(n,part.size) end
    if part.count_min>0 and part.count_min==part.count_max then
        lines[#lines+1]=('Stanzas in part %d: %d'):format(n,part.count_min)
    elseif part.count_min>0 and part.count_max>part.count_min then
        lines[#lines+1]=('Stanzas in part %d: %d to %d'):format(n,part.count_min,part.count_max)
    end
    local rhythm=meter_label(part.some_lines_syllables,pattern(part.some_lines_pattern))
    if rhythm then lines[#lines+1]=('Part %d meter: %s'):format(n,rhythm) end
    local pause=pause_name(part.each_line_caesura_position)
    if pause then lines[#lines+1]=('Caesura: %s'):format(pause) end
    for j,position in ipairs(part.line_caesura_positions or {}) do
        local label=pause_name(position)
        if label then lines[#lines+1]=('Line %d caesura: %s'):format(j+1,label) end
    end
    for j,feet in ipairs(part.line_feet) do
        rhythm=meter_label(feet,pattern(entry(part.line_patterns,j)))
        if rhythm then lines[#lines+1]=('Part %d, line %d: %s'):format(n,j+1,rhythm) end
    end
    for i,id in ipairs(part.refrain_id) do
        local line=entry(part.refrain_line,i)
        if id>=0 or line and line>=0 then
            lines[#lines+1]='This verse part uses a native refrain.'
            break
        end
    end
    if part.flags.end_rhyme_global_pattern or part.flags.end_rhyme_shared_in_stanzas then
        lines[#lines+1]='This verse part uses a shared native rhyme scheme.'
    end
    return lines
end

function poetic_meter(form)
    local lines={}
    local rhythm=meter_label(form.each_line_feet,pattern(form.each_line_pattern))
    if rhythm then
        if pattern(form.each_line_pattern) then
            lines[#lines+1]=form.flags.tone_patterns and 'Tonal meter' or 'Accent meter'
        end
        lines[#lines+1]=rhythm
    end
    local pause=pause_name(form.every_line_caesura_position)
    if pause then lines[#lines+1]=('Caesura: %s'):format(pause) end
    return lines
end

local function poetic_description(form)
    local lines={('Verse parts: %d'):format(#form.parts)}
    local mood=df.poetic_form_mood and form.mood and words(df.poetic_form_mood,form.mood)
    if mood then lines[#lines+1]=('Poem tone: %s'):format(mood) end
    for _,line in ipairs(poetic_meter(form)) do lines[#lines+1]=line end
    for i,part in ipairs(form.parts) do
        for _,line in ipairs(poetic_part_details(part,i+1)) do lines[#lines+1]=line end
    end
    return lines
end

function accompaniment(form)
    local content,score=form.music_written_content_id,form.musical_form_id
    local work=content and content>=0 and df.written_content.find(content)
    if work then return dfhack.df2utf(work.title) end
    local music=score and score>=0 and df.musical_form and df.musical_form.find(score)
    if music then return dfhack.df2utf(dfhack.translation.translateName(music.name)) end
end

local function dancers(lo,hi)
    if lo>0 and lo==hi then return ('Dancers: %d'):format(lo) end
    if lo>0 and hi>=lo then return ('Dancers: %d to %d'):format(lo,hi) end
end

function section_caption(section)
    return dancers(section.section_grouping_number_min,section.section_grouping_number_max)
end

function dance_ensemble(form)
    local lines={}
    local music=accompaniment(form)
    if music then lines[#lines+1]=('Accompaniment: %s'):format(music) end
    local grouping=words(df.dance_form_group_size,form.group_size)
    if grouping then lines[#lines+1]=('Dance grouping: %s'):format(grouping) end
    lines[#lines+1]=dancers(form.group_number_min,form.group_number_max)
    for i,section in ipairs(form.sections) do
        local group=words(df.dance_form_group_size,section.section_grouping)
        if group then lines[#lines+1]=('Section %d grouping: %s'):format(i+1,group) end
        lines[#lines+1]=section_caption(section)
    end
    return lines
end

local function dance_description(form,section,n)
    local lines={}
    local function append(prefix,enum,value)
        local label=words(enum,value)
        if label then lines[#lines+1]=prefix:format(label) end
    end
    local function movement(prefix,name,value,modifier)
        local label=words(df.dance_form_move_type,name)
        if not label then return end
        local text=prefix:format(label)
        local token=df.dance_form_move_type[name]
        if value and value~=0 and step_types[token] then
            text=text..(token=='Turn' and (' (%d degrees)'):format(value) or (' (%d steps)'):format(value))
        end
        lines[#lines+1]=text
        if df.dance_form_move_modifier and modifier and modifier>=0 then
            local style=words(df.dance_form_move_modifier,modifier)
            if style then lines[#lines+1]=('Movement modifier: %s'):format(style) end
        end
    end
    local function step(prefix,moves,index)
        local move=entry(moves,index)
        if move and #move.type>0 then movement(prefix,move.type[0],entry(move.parameter,0),entry(move.modifier,0)) end
    end
    if section then
        append(('Section %d grouping: %%s'):format(n),df.dance_form_group_size,section.section_grouping)
        lines[#lines+1]=dancers(section.section_grouping_number_min,section.section_grouping_number_max)
        append(('Section %d formation: %%s'):format(n),df.dance_form_configuration,section.section_group_shape)
        append(('Section %d path: %%s'):format(n),df.dance_form_movement_path,section.movement_path)
        step(('Section %d basic step: %%s'):format(n),form.moves,section.move_id)
        if section.musical_passage_id and section.musical_passage_id>=0 then
            lines[#lines+1]=('Accompanying passage: %d'):format(section.musical_passage_id+1)
        end
        for j,kind in ipairs(section.type) do
            movement(('Section %d, movement %d: %%s'):format(n,j+1),kind,
                entry(section.parameter,j),entry(section.modifier,j))
        end
        return lines
    end
    local music=accompaniment(form)
    if music then lines[#lines+1]=('Accompaniment: %s'):format(music) end
    lines[#lines+1]=('Dance sections: %d'):format(#form.sections)
    if df.dance_form_context and form.context then append('Dance occasion: %s',df.dance_form_context,form.context) end
    append('Dance grouping: %s',df.dance_form_group_size,form.group_size)
    lines[#lines+1]=dancers(form.group_number_min,form.group_number_max)
    append('Dance formation: %s',df.dance_form_configuration,form.configuration)
    append('Dance path: %s',df.dance_form_movement_path,form.movement_path)
    step('Basic dance step: %s',form.moves,form.basic_movement_index)
    for i,kind in ipairs(form.move_type) do
        movement(('Dance movement %d: %%s'):format(i+1),kind,entry(form.move_parameter,i),entry(form.move_modifier,i))
    end
    for i,move in ipairs(form.moves) do
        for j,kind in ipairs(move.type) do
            movement(('Named step %d, movement %d: %%s'):format(i+1,j+1),kind,
                entry(move.parameter,j),entry(move.modifier,j))
        end
    end
    return lines
end

function dance_section_details(form,section,n)
    return dance_description(form,section,n)
end

function dance_details(form)
    return dance_description(form)
end

function summary(kind,form)
    if kind=='poetic' then return ('Verse parts: %d'):format(#form.parts) end
    return ('Dance sections: %d'):format(#form.sections)
end

function describe(kind,form)
    if kind=='poetic' then return poetic_description(form) end
    if kind=='dance' then
        local lines=dance_description(form)
        for i,section in ipairs(form.sections) do
            for _,line in ipairs(dance_section_details(form,section,i+1)) do lines[#lines+1]=line end
        end
        return lines
    end
    return {}
end

local function add_value(index,key,value)
    local values=index[key]
    if not values then values={};index[key]=values end
    values[value]=true
end

local function choice_groups()
    local groups,setters={},{}
    local function add(key,label,current,values,caption,write)
        if not values then return end
        local ordered={}
        for value in pairs(values) do
            if value~=current then ordered[#ordered+1]=value end
        end
        if #ordered==0 then return end
        table.sort(ordered)
        local options={{label='Keep the native rule',value='native'}}
        for _,value in ipairs(ordered) do
            options[#options+1]={label=caption(value),value=value}
        end
        groups[#groups+1]={key=key,label=label,current_label=caption(current),current_value=current,options=options}
        setters[key]={allowed=values,current=current,write=write}
    end
    return add,groups,setters
end

local function stanza_key(part)
    return ('%d/%s'):format(part.size,tostring(part.flags.verse_paragraph))
end

local function has_refrain(form)
    for _,part in ipairs(form.parts) do
        for _,ref in ipairs(part.refrain_id) do if ref>=0 then return true end end
        for _,line in ipairs(part.refrain_line) do if line>=0 then return true end end
    end
    return false
end

local function uniform_stanza(part)
    if part.size<1 or part.flags.end_rhyme_global_pattern or part.flags.end_rhyme_shared_in_stanzas then return false end
    for _,field in ipairs{'line_endings','line_feet','line_patterns','line_caesura_positions','line_features',
        'additional_features','additional_targets','additional_lines','certain_lines_additional_features',
        'line_mood','line_subject','line_action','line_persona_ind','line_subject_target'} do
        local lines=part[field]
        if lines and #lines>0 then return false end
    end
    return true
end

local function poetic_settings(form,add,validate_with)
    local feet_by_pattern,patterns_by_width,stanza_counts,stanza_sizes,moods={},{},{},{},{}
    local function index_meter(feet,stress)
        if feet>0 then add_value(feet_by_pattern,stress,feet) end
        local code=pattern(stress)
        if code then add_value(patterns_by_width,#code,stress) end
    end
    for value=0,df.poetic_form_pattern._last_item or -1 do
        local code=pattern(value)
        if code then add_value(patterns_by_width,#code,value) end
    end
    for _,other in ipairs(df.global.world.poetic_forms.all) do
        if form.flags.tone_patterns==other.flags.tone_patterns
                and form.features.QuantitativeMeter==other.features.QuantitativeMeter then
            if other.mood and other.mood>=0 then moods[other.mood]=true end
            index_meter(other.each_line_feet,other.each_line_pattern)
            for _,part in ipairs(other.parts) do
                index_meter(part.some_lines_syllables,part.some_lines_pattern)
                for i,feet in ipairs(part.line_feet) do
                    index_meter(feet,entry(part.line_patterns,i) or other.each_line_pattern)
                end
                if part.count_min>0 and part.count_min==part.count_max then
                    add_value(stanza_counts,stanza_key(part),part.count_min)
                end
                if uniform_stanza(part) then add_value(stanza_sizes,tostring(part.flags.verse_paragraph),part.size) end
            end
        end
    end
    if df.poetic_form_mood and form.mood then
        enum_values(df.poetic_form_mood,moods)
        add('mood','Poem tone',form.mood,moods,function(v) return words(df.poetic_form_mood,v) or 'Unspecified' end,
            function(v) form.mood=v end)
    end
    local function meter(key,title,feet,stress,set_feet,set_pattern)
        local code=pattern(stress)
        if feet>0 and set_feet then
            local values={}
            for _,candidate in ipairs{feet-1,feet+1} do
                if feet_by_pattern[stress] and feet_by_pattern[stress][candidate] then values[candidate]=true end
            end
            add(key..'_length',title,feet,values,function(value)
                return meter_label(value,pattern(stress))
            end,set_feet)
        end
        if code and set_pattern then
            local values={}
            for value in pairs(patterns_by_width[#code] or {}) do
                if feet==0 or (feet_by_pattern[value] and feet_by_pattern[value][feet]) then values[value]=true end
            end
            add(key..'_pattern',title,stress,values,function(value)
                return ('Pattern %s'):format(pattern(value))
            end,set_pattern)
        end
        validate_with(function(changes)
            local next_feet,next_stress=changes[key..'_length'],changes[key..'_pattern']
            if not next_feet or not next_stress or next_feet=='native' or next_stress=='native' then return true end
            local lengths=feet_by_pattern[next_stress]
            return lengths and lengths[next_feet]
        end)
    end
    meter('line_meter','Poem meter',form.each_line_feet,form.each_line_pattern,
        function(v) form.each_line_feet=v end,function(v) form.each_line_pattern=v end)
    local linked=has_refrain(form)
    for i,part in ipairs(form.parts) do
        local n=i+1
        local key='part_'..n
        if not linked and not part.flags.end_rhyme_global_pattern and part.count_min>0 and part.count_max>=part.count_min then
            local choices={}
            if part.count_max>part.count_min then
                for count=part.count_min,part.count_max do choices[count]=true end
            else
                local observed=stanza_counts[stanza_key(part)] or {}
                for _,candidate in ipairs{part.count_min-1,part.count_min+1} do
                    if observed[candidate] then choices[candidate]=true end
                end
            end
            local current=part.count_min==part.count_max and part.count_min or -1
            add(key..'_count',('Stanza count in part %d'):format(n),current,choices,function(v)
                return ('Stanza count: %d'):format(v)
            end,function(v) part.count_min,part.count_max=v,v end)
        end
        if not linked and uniform_stanza(part) then
            add(key..'_size',('Stanza length in part %d'):format(n),part.size,
                stanza_sizes[tostring(part.flags.verse_paragraph)],function(v)
                    return ('Lines per stanza: %d'):format(v)
                end,function(v) part.size=v end)
        end
        meter(key..'_meter',('Meter in part %d'):format(n),part.some_lines_syllables,part.some_lines_pattern,
            function(v) part.some_lines_syllables=v end,function(v) part.some_lines_pattern=v end)
        for j,feet in ipairs(part.line_feet) do
            local stress=entry(part.line_patterns,j)
            local label=('Part %d, line %d meter'):format(n,j+1)
            local set_pattern=pattern(stress) and function(v) part.line_patterns[j]=v end
            meter(key..'_line_'..(j+1),label,feet,stress or form.each_line_pattern,
                function(v) part.line_feet[j]=v end,set_pattern)
        end
    end
end

local function step_key(kind,modifier,location,value)
    if not step_types[df.dance_form_move_type[kind]] or not value or value==0 then return end
    local flags=location and location.whole or 0
    return ('%d/%d/%d/%s'):format(kind,modifier or -1,flags,value<0 and 'left' or 'right')
end

local function formation_key(group,lo,hi)
    if group~=df.dance_form_group_size.Partner and group~=df.dance_form_group_size.Group then return end
    return ('%d/%d/%d'):format(group,lo,hi)
end

local function dance_settings(form,add,validate_with)
    local shapes,parameters,paths,contexts,modifiers_by_step,types_by_step,observed={},{},{},{},{},{},{}
    local function component_key(kind,modifier,flags,value)
        return ('%d/%d/%d/%s'):format(kind,modifier,flags,tostring(value))
    end
    local function modifier_key(kind,flags,value)
        return ('%d/%d/%s'):format(kind,flags,tostring(value))
    end
    local function index_shape(group,lo,hi,shape)
        local key=formation_key(group,lo,hi)
        if key and shape>=0 then add_value(shapes,key,shape) end
    end
    local function index_steps(kinds,modifiers,locations,values)
        for i,kind in ipairs(kinds) do
            local value=entry(values,i)
            local modifier,loc=entry(modifiers,i) or -1,entry(locations,i)
            local flags=loc and loc.whole or 0
            local key=step_key(kind,modifier,loc,value)
            if key then add_value(parameters,key,value) end
            if modifier>=0 then add_value(modifiers_by_step,modifier_key(kind,flags,value),modifier) end
            if step_types[df.dance_form_move_type[kind]] and df.dance_form_move_type[kind]~='Turn' then
                add_value(types_by_step,modifier_key(modifier,flags,value),kind)
            end
            observed[component_key(kind,modifier,flags,value)]=true
        end
    end
    local function path_key(group,lo,hi)
        return ('%d/%d/%d'):format(group,lo,hi)
    end
    local function index_path(group,lo,hi,path)
        if group>=0 and path>=0 then add_value(paths,path_key(group,lo,hi),path) end
    end
    for _,other in ipairs(df.global.world.dance_forms.all) do
        if other.context and other.context>=0 then contexts[other.context]=true end
        index_shape(other.group_size,other.group_number_min,other.group_number_max,other.configuration)
        index_path(other.group_size,other.group_number_min,other.group_number_max,other.movement_path)
        index_steps(other.move_type,other.move_modifier,other.move_location,other.move_parameter)
        for _,section in ipairs(other.sections) do
            index_shape(section.section_grouping,section.section_grouping_number_min,
                section.section_grouping_number_max,section.section_group_shape)
            index_path(section.section_grouping,section.section_grouping_number_min,
                section.section_grouping_number_max,section.movement_path)
            index_steps(section.type,section.modifier,section.location,section.parameter)
        end
        for _,move in ipairs(other.moves) do
            index_steps(move.type,move.modifier,move.location,move.parameter)
        end
    end
    local function formation(key,label,group,lo,hi,shape,write)
        if shape<0 then return end
        add(key,label,shape,shapes[formation_key(group,lo,hi)],function(v)
            return words(df.dance_form_configuration,v)
        end,write)
    end
    local function travel(key,label,group,lo,hi,path,write)
        if path<0 then return end
        add(key,label,path,paths[path_key(group,lo,hi)],function(v)
            return words(df.dance_form_movement_path,v)
        end,write)
    end
    local function steps(key,title,kinds,modifiers,locations,values)
        for i,kind in ipairs(kinds) do
            local value=entry(values,i)
            local modifier,loc=entry(modifiers,i),entry(locations,i)
            local flags=loc and loc.whole or 0
            local step_key_name=key..'_'..(i+1)
            local description=title:format(i+1)
            local id=step_key(kind,modifier,loc,value)
            if id then
                add(step_key_name,description,value,parameters[id],function(v)
                    if df.dance_form_move_type[kind]=='Turn' then return ('Turn angle: %d degrees'):format(math.abs(v)) end
                    return ('Step count: %d'):format(v)
                end,function(v) values[i]=v end)
            end
            if df.dance_form_move_modifier and modifier then
                add(step_key_name..'_modifier',('Modifier for %s'):format(description),modifier,
                    modifiers_by_step[modifier_key(kind,flags,value)],function(v)
                        return words(df.dance_form_move_modifier,v) or 'Unspecified'
                    end,function(v) modifiers[i]=v end)
            end
            if step_types[df.dance_form_move_type[kind]] and df.dance_form_move_type[kind]~='Turn' then
                add(step_key_name..'_kind',('Movement type for %s'):format(description),kind,
                    types_by_step[modifier_key(modifier or -1,flags,value)],function(v)
                        return words(df.dance_form_move_type,v)
                    end,function(v) kinds[i]=v end)
            end
            validate_with(function(choices)
                local function selected(name,original)
                    local choice=choices[name]
                    return choice and choice~='native' and choice or original
                end
                return observed[component_key(selected(step_key_name..'_kind',kind),
                    selected(step_key_name..'_modifier',modifier or -1),flags,selected(step_key_name,value))]
            end)
        end
    end
    if df.dance_form_context and form.context then
        enum_values(df.dance_form_context,contexts)
        add('context','Dance occasion',form.context,contexts,function(v)
            return words(df.dance_form_context,v) or 'Unspecified'
        end,function(v) form.context=v end)
    end
    local function basic_step(key,label,current,write)
        local existing=entry(form.moves,current)
        if not existing or not existing.flag.BasicMovement then return end
        local candidates={}
        for i,move in ipairs(form.moves) do
            if move.flag.BasicMovement and #move.type>0 then candidates[i]=true end
        end
        add(key,label,current,candidates,function(v)
            return ('Basic step %d: %s'):format(v+1,words(df.dance_form_move_type,form.moves[v].type[0]))
        end,write)
    end
    formation('formation','Dance formation',form.group_size,form.group_number_min,form.group_number_max,
        form.configuration,function(v) form.configuration=v end)
    travel('path','Dance path',form.group_size,form.group_number_min,form.group_number_max,form.movement_path,
        function(v) form.movement_path=v end)
    basic_step('basic_step','Basic dance step',form.basic_movement_index,function(v) form.basic_movement_index=v end)
    steps('dance_step','Dance movement %d',form.move_type,form.move_modifier,form.move_location,form.move_parameter)
    for i,section in ipairs(form.sections) do
        local n=i+1
        local key='section_'..n
        formation(key..'_formation',('Formation in section %d'):format(n),section.section_grouping,
            section.section_grouping_number_min,section.section_grouping_number_max,section.section_group_shape,
            function(v) section.section_group_shape=v end)
        travel(key..'_path',('Path in section %d'):format(n),section.section_grouping,
            section.section_grouping_number_min,section.section_grouping_number_max,section.movement_path,
            function(v) section.movement_path=v end)
        basic_step(key..'_basic_step',('Basic step in section %d'):format(n),section.move_id,function(v) section.move_id=v end)
        steps(key..'_step',('Section %d, movement %%d'):format(n),section.type,section.modifier,section.location,section.parameter)
    end
    for i,move in ipairs(form.moves) do
        steps('move_'..(i+1),('Named step %d, movement %%d'):format(i+1),move.type,move.modifier,move.location,move.parameter)
    end
end

local function build(kind,form)
    local add,groups,setters=choice_groups()
    local validators={}
    local function validate_with(test) validators[#validators+1]=test end
    if kind=='poetic' then poetic_settings(form,add,validate_with) end
    if kind=='dance' then dance_settings(form,add,validate_with) end
    return groups,setters,validators
end

function settings(kind,form)
    local groups=build(kind,form)
    return groups
end

function apply(kind,variant,choices)
    if kind~='poetic' and kind~='dance' then return nil,'The selected form rule is unavailable.' end
    choices=choices or {}
    local _,setters,validators=build(kind,variant)
    for key,value in pairs(choices) do
        local setting=setters[key]
        if value~='native' and (not setting or not setting.allowed[value] or setting.current==value) then
            return nil,'The selected form rule is unavailable.'
        end
    end
    for _,valid in ipairs(validators) do
        if not valid(choices) then return nil,'This combination is unavailable in the current form.' end
    end
    for key,value in pairs(choices) do
        if value~='native' then setters[key].write(value) end
    end
    return true
end
