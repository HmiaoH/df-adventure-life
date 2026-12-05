-- Copies of a generated form own all of their nested vectors. A composition
-- can therefore vary one score without changing any earlier work in the world.
--@ module=true
local owned={
    musical_form={passages='musical_form_passage',instruments='musical_form_instruments',
        melodies='musical_form_melodies',play_order='musical_form_play_orderst'},
    musical_form_passage={melodies='musical_form_melodies'},
    musical_form_melodies={intervals='musical_form_interval'},
    poetic_form={parts='poetic_form_part',perspectives='poetic_form_perspective'},
    dance_form={sections='dance_form_section',moves='dance_form_move'},
}

local function clone(source,name)
    local dest=df[name]:new()
    local ok,why=pcall(function()
        for field,value in pairs(source) do
            local child=owned[name] and owned[name][field]
            if child then
                for _,old in ipairs(value) do dest[field]:insert('#',clone(old,child)) end
            elseif type(value)=='userdata' and value._kind=='container' and tostring(value._type):sub(-2)=='[]' then
                for i=0,#value-1 do dest[field][i]=value[i] end
            elseif type(value)=='userdata' then dest[field]:assign(value)
            else dest[field]=value end
        end
    end)
    if not ok then dest:delete();error(why) end
    return dest
end

function inspect(kind,form,settings,changes,read)
    if not next(changes) then return read(form) end
    local trial=clone(form,kind..'_form')
    return dfhack.with_finalize(function() trial:delete() end,function()
        local ok,message=settings.apply(kind,trial,changes)
        if not ok then return {message or 'The form settings are no longer available.'} end
        return read(trial)
    end)
end

function preview(kind,form,settings,changes)
    return inspect(kind,form,settings,changes,function(candidate) return settings.describe(kind,candidate) end)
end

function validate(kind,form,settings,changes)
    if not next(changes) then return true end
    local trial=clone(form,kind..'_form')
    return dfhack.with_finalize(function() trial:delete() end,function()
        return settings.apply(kind,trial,changes)
    end)
end

local function set_name(target,title,name)
    if not name then
        if title and title~='' then target.nickname=title end
        return
    end
    target.first_name=dfhack.utf2df(name.first_name or '')
    target.nickname=dfhack.utf2df(name.nickname or '')
    target.language,target.has_name=name.language,true
    for i=0,#target.words-1 do
        target.words[i],target.parts_of_speech[i]=name.words[i+1],name.parts[i+1]
    end
end

function create_variant(kind,form,settings,author,ids,changes,title,name)
    assert(form and ids,'The form settings are no longer available.')
    local tag=kind..'_form'
    local next_id=tag..'_next_id'
    local all=df.global.world[tag..'s'].all
    local utils=require('utils')
    local copy=clone(form,tag)
    local inserted,known_index
    local ok,why=pcall(function()
        local accepted,message=settings.apply(kind,copy,changes)
        assert(accepted,message or 'The form settings are no longer available.')
        copy.id=math.max(df.global[next_id],#all>0 and all[#all-1].id+1 or 0)
        copy.original_author=author
        set_name(copy.name,title,name)
        all:insert('#',copy)
        inserted=true
        local learned,_,index=utils.insert_sorted(ids,copy.id)
        if learned then known_index=index end
        df.global[next_id]=copy.id+1
    end)
    if not ok then
        if known_index then ids:erase(known_index) end
        if inserted then all:erase(#all-1) end
        copy:delete()
        error(why)
    end
    return copy
end
