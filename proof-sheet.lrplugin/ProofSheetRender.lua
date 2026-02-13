-- ProofSheetRender.lua
-- Builds and executes ImageMagick commands to compose the final proof sheet.
-- All shell commands use the bundled `magick` binary (v7 syntax).

local LrTasks       = import 'LrTasks'
local LrFileUtils   = import 'LrFileUtils'
local LrPathUtils   = import 'LrPathUtils'
local LrErrors      = import 'LrErrors'

local ProofSheetLayout = require 'ProofSheetLayout'

local ProofSheetRender = {}

----------------------------------------------------------------
-- Platform helpers
----------------------------------------------------------------

local function getPlatform()
    local sep = package.config:sub(1, 1)
    return sep == '\\' and 'win' or 'mac'
end

local function getMagickPath()
    local pluginPath = _PLUGIN.path
    local platform   = getPlatform()
    if platform == 'win' then
        return pluginPath .. '/bin/win/magick.exe'
    else
        return pluginPath .. '/bin/mac/magick'
    end
end

-- Wrap a path in quotes for safe shell usage
local function q(path)
    return '"' .. path .. '"'
end

-- Pick the best available sans-serif font for the current OS.
-- ImageMagick resolves these names via its font list / fontconfig.
local function getFont()
    if getPlatform() == 'mac' then
        return 'Helvetica'
    else
        return 'Arial'
    end
end

----------------------------------------------------------------
-- ensureMagick()
-- Verifies the bundled binary exists and is executable.
-- Returns the quoted path or raises an error.
----------------------------------------------------------------
local function ensureMagick()
    local magick = getMagickPath()
    if not LrFileUtils.exists(magick) then
        LrErrors.throwUserError(
            "ImageMagick binary not found at:\n" .. magick ..
            "\n\nPlease download the portable ImageMagick build for your platform " ..
            "and place the 'magick' executable in the plugin's bin/ folder.\n" ..
            "See the README for details."
        )
    end

    -- On macOS, ensure the binary is executable
    if getPlatform() == 'mac' then
        LrTasks.execute('chmod +x ' .. q(magick))
    end

    return magick
end

----------------------------------------------------------------
-- run(cmd)
-- Execute a shell command, returning (exitCode, output).
-- Raises on non-zero exit if captureErrors is not set.
----------------------------------------------------------------
local function run(cmd)
    local exitCode = LrTasks.execute(cmd)
    return exitCode
end

----------------------------------------------------------------
-- renderProofSheet(params) -> outputPath
--
-- params fields:
--   thumbPaths   : ordered list of { path, rating, pickStatus }
--   metadata     : table with rollNumber, dateShot, filmStock, etc.
--   sizeName     : "8x10" or "4x6"
--   outputDir    : directory to write the final JPG
--   tempDir      : scratch directory for intermediate files
--   progressFn   : function(fraction, message) for progress updates
----------------------------------------------------------------
function ProofSheetRender.renderProofSheet(params)
    local magick     = ensureMagick()
    local magickQ    = q(magick)
    local preset     = ProofSheetLayout.getPreset(params.sizeName)
    local grid       = ProofSheetLayout.computeGrid(preset, #params.thumbPaths)
    local font       = getFont()
    local tempDir    = params.tempDir
    local progressFn = params.progressFn or function() end

    ------------------------------------------------------------
    -- Step 1: Resize each thumbnail to cell dimensions
    ------------------------------------------------------------
    progressFn(0.1, "Resizing thumbnails...")

    local resizedPaths = {}
    for i, item in ipairs(params.thumbPaths) do
        local outPath = LrPathUtils.child(tempDir, string.format("cell_%04d.jpg", i))
        local cmd = string.format(
            '%s %s -resize %dx%d -gravity center -extent %dx%d -background white %s',
            magickQ,
            q(item.path),
            grid.cellWidth, grid.cellHeight,
            grid.cellWidth, grid.cellHeight,
            q(outPath)
        )
        local exitCode = run(cmd)
        if exitCode ~= 0 then
            LrErrors.throwUserError("Failed to resize thumbnail " .. i .. ". ImageMagick exited with code " .. tostring(exitCode))
        end
        resizedPaths[i] = outPath
    end

    ------------------------------------------------------------
    -- Step 2: Create the blank canvas
    ------------------------------------------------------------
    progressFn(0.3, "Creating canvas...")

    local canvasPath = LrPathUtils.child(tempDir, "canvas.jpg")
    local cmd = string.format(
        '%s -size %dx%d xc:white %s',
        magickQ,
        preset.canvasWidth, preset.canvasHeight,
        q(canvasPath)
    )
    local exitCode = run(cmd)
    if exitCode ~= 0 then
        LrErrors.throwUserError("Failed to create canvas. ImageMagick exited with code " .. tostring(exitCode))
    end

    ------------------------------------------------------------
    -- Step 3: Composite each thumbnail onto the canvas
    ------------------------------------------------------------
    progressFn(0.4, "Compositing thumbnails...")

    -- Build a single composite command to overlay all cells at once.
    -- ImageMagick v7 supports multiple -page / -composite operations,
    -- but the clearest approach is sequential composites or a single
    -- command with -draw. We batch composites in groups to avoid
    -- overly long command lines.

    local currentCanvas = canvasPath
    for i, cell in ipairs(grid.cells) do
        local nextCanvas = LrPathUtils.child(tempDir, string.format("comp_%04d.jpg", i))
        cmd = string.format(
            '%s %s %s -geometry +%d+%d -composite %s',
            magickQ,
            q(currentCanvas),
            q(resizedPaths[i]),
            cell.x, cell.y,
            q(nextCanvas)
        )
        exitCode = run(cmd)
        if exitCode ~= 0 then
            LrErrors.throwUserError("Failed to composite thumbnail " .. i .. ". ImageMagick exited with code " .. tostring(exitCode))
        end

        -- Clean up previous canvas iteration to save disk space
        if currentCanvas ~= canvasPath or i > 1 then
            -- keep original canvas for safety; delete intermediate composites
        end
        if i > 1 then
            local prev = LrPathUtils.child(tempDir, string.format("comp_%04d.jpg", i - 1))
            pcall(function() LrFileUtils.delete(prev) end)
        end

        currentCanvas = nextCanvas

        -- Update progress proportionally
        local frac = 0.4 + (0.3 * i / #grid.cells)
        progressFn(frac, string.format("Compositing thumbnail %d of %d...", i, #grid.cells))
    end

    ------------------------------------------------------------
    -- Step 4: Add frame numbers and indicators below each cell
    ------------------------------------------------------------
    progressFn(0.75, "Adding frame numbers...")

    -- Build draw commands for all frame labels in one pass
    local drawArgs = {}
    for i, slot in ipairs(grid.numberSlots) do
        local item  = params.thumbPaths[i]
        local label = ProofSheetLayout.buildFrameLabel(i, item.rating, item.pickStatus)
        -- Escape special characters for ImageMagick -draw text
        label = label:gsub("'", "\\'")
        drawArgs[#drawArgs + 1] = string.format(
            "-fill black -font %s -pointsize %d -gravity NorthWest " ..
            "-annotate +0+0 ' '",  -- placeholder, we'll use individual annotate calls
            font, preset.numberFont
        )
    end

    -- Use -annotate with absolute positioning for each label
    local annotateParts = { magickQ, q(currentCanvas) }
    annotateParts[#annotateParts + 1] = string.format("-font %s -pointsize %d -fill black", font, preset.numberFont)

    for i, slot in ipairs(grid.numberSlots) do
        local item  = params.thumbPaths[i]
        local label = ProofSheetLayout.buildFrameLabel(i, item.rating, item.pickStatus)
        -- Escape quotes and backslashes for shell
        label = label:gsub("\\", "\\\\"):gsub('"', '\\"')
        -- Use gravity NorthWest with absolute translate for each annotation
        annotateParts[#annotateParts + 1] = string.format(
            '-gravity NorthWest -annotate +%d+%d "%s"',
            slot.x, slot.y, label
        )
    end

    local numberedCanvas = LrPathUtils.child(tempDir, "numbered.jpg")
    annotateParts[#annotateParts + 1] = q(numberedCanvas)

    cmd = table.concat(annotateParts, " ")
    exitCode = run(cmd)
    if exitCode ~= 0 then
        LrErrors.throwUserError("Failed to add frame numbers. ImageMagick exited with code " .. tostring(exitCode))
    end

    currentCanvas = numberedCanvas

    ------------------------------------------------------------
    -- Step 5: Draw the header (title, metadata, rule line)
    ------------------------------------------------------------
    progressFn(0.85, "Drawing header...")

    local headerLines = ProofSheetLayout.formatHeaderLines(params.metadata)
    local headerParts = { magickQ, q(currentCanvas) }

    -- "PROOF SHEET" title
    local titleY = preset.margin
    headerParts[#headerParts + 1] = string.format(
        '-gravity NorthWest -font %s -pointsize %d -fill "#666666" -annotate +%d+%d "PROOF SHEET"',
        font, preset.headerFont, preset.margin, titleY
    )

    -- Metadata lines
    local lineY = titleY + math.floor(preset.headerFont * 2)
    local lineSpacing = math.floor(preset.metaFont * 1.6)
    for _, line in ipairs(headerLines) do
        local escaped = line:gsub("\\", "\\\\"):gsub('"', '\\"')
        headerParts[#headerParts + 1] = string.format(
            '-font %s -pointsize %d -fill black -annotate +%d+%d "%s"',
            font, preset.metaFont, preset.margin, lineY, escaped
        )
        lineY = lineY + lineSpacing
    end

    -- Horizontal rule below header
    headerParts[#headerParts + 1] = string.format(
        '-stroke "#CCCCCC" -strokewidth 1 -draw "line %d,%d %d,%d" -stroke none',
        preset.margin, preset.ruleY,
        preset.canvasWidth - preset.margin, preset.ruleY
    )

    local headeredCanvas = LrPathUtils.child(tempDir, "headered.jpg")
    headerParts[#headerParts + 1] = q(headeredCanvas)

    cmd = table.concat(headerParts, " ")
    exitCode = run(cmd)
    if exitCode ~= 0 then
        LrErrors.throwUserError("Failed to draw header. ImageMagick exited with code " .. tostring(exitCode))
    end

    currentCanvas = headeredCanvas

    ------------------------------------------------------------
    -- Step 6: Set DPI metadata and save final output
    ------------------------------------------------------------
    progressFn(0.95, "Saving final image...")

    -- Build output filename
    local filename
    local roll = params.metadata.rollNumber or ""
    local date = params.metadata.dateShot or ""
    roll = roll:gsub("[^%w%-_]", "")  -- sanitize for filename
    date = date:gsub("[^%w%-_]", "")

    if roll ~= "" or date ~= "" then
        local parts = { "proof" }
        if roll ~= "" then parts[#parts + 1] = roll end
        if date ~= "" then parts[#parts + 1] = date end
        filename = table.concat(parts, "_") .. ".jpg"
    else
        filename = "proof_sheet_" .. os.date("%Y%m%d_%H%M%S") .. ".jpg"
    end

    local outputPath = LrPathUtils.child(params.outputDir, filename)

    -- Ensure we don't overwrite — append a counter if file exists
    local counter = 1
    while LrFileUtils.exists(outputPath) do
        local base = filename:sub(1, -5) -- strip .jpg
        outputPath = LrPathUtils.child(params.outputDir, base .. "_" .. counter .. ".jpg")
        counter = counter + 1
    end

    cmd = string.format(
        '%s %s -density %d -quality 95 %s',
        magickQ,
        q(currentCanvas),
        preset.dpi,
        q(outputPath)
    )
    exitCode = run(cmd)
    if exitCode ~= 0 then
        LrErrors.throwUserError("Failed to save final proof sheet. ImageMagick exited with code " .. tostring(exitCode))
    end

    progressFn(1.0, "Done!")

    return outputPath
end

return ProofSheetRender
