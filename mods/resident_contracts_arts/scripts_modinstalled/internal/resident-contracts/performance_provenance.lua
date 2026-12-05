-- Keep composition identity and its optional sources under the existing save keys.
--@ module=true
local function after(year,tick,earlier_year,earlier_tick)
    return year>earlier_year or year==earlier_year and tick>=earlier_tick
end

function composition_source(book,family,id)
    local best
    for _,lesson in ipairs(book.performance_learning and book.performance_learning.lessons or {}) do
        if lesson.family==family and lesson.form==id and lesson.taught_year and
                (not best or after(lesson.taught_year,lesson.taught_tick,best.taught_year,best.taught_tick)) then best=lesson end
    end
    if best then
        return {lesson=best.id,teacher=best.teacher,teacher_name=best.teacher_name,
            source_work=best.source_work,source_performance=best.source_performance}
    end
    local records=book.bard and book.bard.records or {}
    for i=#records,1,-1 do
        local r=records[i]
        if r.engine_learned and r.engine_learned[family]==id then
            return {source_work=r.piece>=0 and r.piece or nil,source_performance=r.id}
        end
    end
end

function remember_composition(book,composition,work)
    local record=composition.source or {}
    record.work,record.title,record.author=work.id,utf8.len(work.title) and work.title or dfhack.df2utf(work.title),work.author
    record.family,record.source_form,record.result_form=composition.family,composition.form,work.poetic_form
    record.subject,record.site=composition.spec,composition.site
    record.year,record.tick=df.global.cur_year,df.global.cur_year_tick
    local history=book.performance_learning
    if not history then history={lessons={},compositions={}};book.performance_learning=history end
    history.compositions=history.compositions or {}
    history.compositions[tostring(work.id)]=record
end

function provenance(book,work_id)
    local compositions=book.performance_learning and book.performance_learning.compositions
    return compositions and compositions[tostring(work_id)]
end
