-- Storage report for Tradewright saved files (developer tool, never deployed; Lua 5.1).
--
--   lua5.1 scripts/storage-report.lua [--migrate] [--project <days>] [--out <folder>] <SavedVariables folder>
--   npm run storage:report -- [options] <SavedVariables folder>
--
-- Per saved file: size, different constants against the limit the game loads, format version of
-- each saved global, the sections that cost the most, and whether luac5.1 compiles the file (it fails
-- exactly where the game refuses a file). The input folder is only read.
--   --migrate       run the addon's migration steps on a copy, compare prices before and after,
--                   write the result to --out (default: a temporary folder) and compile it
--   --project <n>   add n generated scan days to the auction file and report how full it gets

local scriptDir = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local repo = scriptDir .. "/.."
local Report = dofile(scriptDir .. "/storage-report/common.lua")(repo)

local WARN_SHARE = 0.8
local SECTION_DEPTH = 4
local SECTIONS_SHOWN = 8

local function parseArgs(argv)
	local options = { folder = nil, migrate = false, project = nil, out = nil }
	local index = 1
	while index <= #argv do
		local value = argv[index]
		if value == "--migrate" then
			options.migrate = true
		elseif value == "--project" then
			index = index + 1
			options.project = tonumber(argv[index])
		elseif value == "--out" then
			index = index + 1
			options.out = argv[index]
		else
			options.folder = value
		end
		index = index + 1
	end
	return options
end

local function megabytes(bytes)
	return string.format("%.1f MB", bytes / 1e6)
end

local function printSections(globals)
	local rows = Report.SectionCosts(globals, SECTION_DEPTH)
	for index = 1, math.min(SECTIONS_SHOWN, #rows) do
		local row = rows[index]
		print(string.format("    %-60s %8d found only here", row.section:sub(1, 60), row.only))
	end
end

local function printVersions(globals)
	local parts = {}
	for _, name in ipairs(Report.SortedKeys(globals)) do
		local value = globals[name]
		if not Report.SFL.STEPS[name] then -- not versioned: the last export, the bag module's old file
			value = nil
		end
		if type(value) == "table" and value.formatVersion then
			parts[#parts + 1] = string.format("%s v%d", name, value.formatVersion)
		elseif type(value) == "table" then
			parts[#parts + 1] = name .. " v0 (from before versions were kept)"
		end
	end
	print("  format: " .. (#parts > 0 and table.concat(parts, ", ") or "-"))
end

--- One file's lines; returns its share of the limit.
local function reportFile(path)
	local globals = Report.LoadSavedFile(path)
	local count = Report.CountFile(globals)
	local share = count / Report.SFL.CONSTANT_LIMIT
	local compiles, compileError = Report.Compiles(path)
	print(string.format("%s  %s  %d constants (%.0f %% of the limit)%s", path:match("[^/\\]+$"), megabytes(Report.FileSize(path)),
		count, share * 100, share >= WARN_SHARE and "  WARNING: close to the limit" or ""))
	printVersions(globals)
	print("  luac5.1: " .. (compiles and "loads" or ("REFUSED: " .. tostring(compileError))))
	printSections(globals)
	return share
end

local function main()
	local options = parseArgs(arg or {})
	if not options.folder then
		print("usage: lua5.1 scripts/storage-report.lua [--migrate] [--project <days>] [--out <folder>] <SavedVariables folder>")
		os.exit(2)
	end
	local files = Report.SavedFiles(options.folder)
	if #files == 0 then
		print("No Tradewright saved files in " .. options.folder)
		os.exit(2)
	end
	local worst = 0
	for _, path in ipairs(files) do
		worst = math.max(worst, reportFile(path))
	end
	local ok = true
	if options.migrate then
		ok = dofile(scriptDir .. "/storage-report/migrate.lua")(Report, files, options.out) and ok
	end
	if options.project then
		dofile(scriptDir .. "/storage-report/project.lua")(Report, files, options.project)
	end
	if not ok or worst >= 1 then
		os.exit(1)
	end
end

main()
