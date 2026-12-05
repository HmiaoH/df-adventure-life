-- Export one archived player-authored edition as UTF-8 Markdown.
--@ module=true
local archive=reqscript('internal/resident-contracts/book_archive')

USAGE='resident-contracts export-book "书名" [--edition 归档ID]\n'..
    'resident-contracts export-book --edition 归档ID\n导出当前已加载世界中归档的一版自撰书籍。'

local function escape(text)
    return (tostring(text):gsub('([\\`*_%[%]<>#])','\\%1'):gsub('\r?\n','\n  '))
end

function markdown(edition)
    local parts={'# '..escape(edition.title)}
    local function line(lines,label,value)
        if value~=nil and value~='' then lines[#lines+1]='- '..label..'：'..escape(value) end
    end

    local identity={}
    line(identity,'归档 ID',edition.id)
    line(identity,'世界存档',edition.world)
    line(identity,'根作品 ID',edition.root)
    line(identity,'定稿物品 ID',edition.item)
    parts[#parts+1]=table.concat(identity,'\n')

    for index,section in ipairs(archive.sections(edition)) do
        if index>1 then parts[#parts+1]='## '..escape(section.title) end
        local properties={}
        for _,field in ipairs(section.fields) do line(properties,field.label,field.value) end
        parts[#parts+1]=table.concat(properties,'\n')
        if section.section_title then parts[#parts+1]='## '..escape(section.section_title) end
        if section.body and section.body~='' then parts[#parts+1]=section.body end
    end
    return table.concat(parts,'\n\n')..'\n'
end

local function write_markdown(edition,document)
    local fs=dfhack.filesystem
    local directory=dfhack.getConfigPath()..'/resident-contracts/book-exports'
    if not fs.mkdir_recursive(directory) then return nil,'无法建立导出目录 '..directory end

    local used={}
    for _,name in ipairs(fs.listdir(directory) or {}) do used[name:lower()]=true end
    local base=('book-edition-%d-%d'):format(edition.id,edition.root)
    local sequence=1
    while true do
        local name=base..(sequence==1 and '' or '-'..sequence)..'.md'
        local path=directory..'/'..name
        local lock=path..'.lock'
        if not used[name] and not fs.exists(path) then
            -- mkdir reserves a suffix across game instances. Only publish the
            -- completed file, so write failures do not leave a partial export.
            if fs.mkdir(lock) then
                if not fs.exists(path) then
                    local temporary=lock..'/book.tmp'
                    local file,why=io.open(temporary,'wb')
                    local written,closed,close_error
                    if file then
                        written,why=file:write(document)
                        closed,close_error=file:close()
                    end
                    if written and closed and not fs.exists(path) then written,why=os.rename(temporary,path)
                    else written,why=nil,why or close_error or '同名文件已出现' end
                    if not written then os.remove(temporary) end
                    fs.rmdir(lock)
                    if written then return path end
                    return nil,why
                end
                fs.rmdir(lock)
            elseif not fs.exists(lock) and not used[name..'.lock'] then
                return nil,'无法在导出目录保留文件名 '..path
            end
        end
        sequence=sequence+1
    end
end

local function parse(...)
    local count=select('#',...)
    local first,second,third=...
    if count==1 and first~='' and first~='--edition' then return first end
    local title,id
    if count==2 and first=='--edition' then id=second
    elseif count==3 and second=='--edition' and first~='' then title,id=first,third end
    if id and id:match('^%d+$') then
        id=tonumber(id)
        if math.type(id)=='integer' and id>=1 then return title,id end
    end
end

function run(...)
    if (...)=='--help' and select('#',...)==1 then print(USAGE);return end
    local title,id=parse(...)
    if not title and not id then qerror(USAGE) end
    if not dfhack.isWorldLoaded() then qerror('请先加载要导出的书籍所在的世界。') end

    local edition
    if id then
        edition=archive.edition(id)
        if not edition then qerror(('当前世界没有归档 #%d。'):format(id)) end
        if title and edition.title~=title then qerror(('归档 #%d 的书名为《%s》。'):format(id,edition.title)) end
    else
        local hits=archive.named(title)
        if #hits==0 then qerror(('当前世界的自撰书籍归档里没有《%s》。'):format(title)) end
        if #hits>1 then
            for _,hit in ipairs(hits) do
                local author=hit.author_name or ('作者 #%d'):format(hit.author)
                print(('归档 #%d · %s · 根作品 #%d'):format(hit.id,author,hit.root))
            end
            qerror(('《%s》有多条归档，请用 --edition 指定。'):format(title))
        end
        edition=hits[1]
    end

    local path,why=write_markdown(edition,markdown(edition))
    if not path then qerror('无法写入 Markdown：'..tostring(why)) end
    print('已导出 '..path)
end
