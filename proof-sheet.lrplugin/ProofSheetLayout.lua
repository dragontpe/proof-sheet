-- ProofSheetLayout.lua
-- Pure layout computation for proof sheet grid. No side effects — all functions
-- take parameters and return layout tables, making them easy to test independently.

local ProofSheetLayout = {}

-- Layout presets keyed by output size name.
-- All measurements in pixels at 300dpi.
local presets = {
    ["8x10"] = {
        canvasWidth   = 2400,
        canvasHeight  = 3000,
        dpi           = 300,
        margin        = 75,       -- 0.25 inch
        columns       = 6,
        cellAspect    = 3 / 2,    -- landscape 35mm frame
        gap           = 4,
        headerHeight  = 300,
        headerFont    = 14,       -- ~10pt at 300dpi
        metaFont      = 13,       -- ~9pt at 300dpi
        numberFont    = 14,       -- ~10pt at 300dpi
        numberRowH    = 30,
        ruleY         = 290,      -- y position of header rule
        thumbLong     = 800,      -- export size (longest edge)
    },
    ["4x6"] = {
        canvasWidth   = 1800,
        canvasHeight  = 1200,
        dpi           = 300,
        margin        = 50,
        columns       = 6,
        cellAspect    = 3 / 2,
        gap           = 4,
        headerHeight  = 140,
        headerFont    = 11,
        metaFont      = 10,
        numberFont    = 11,
        numberRowH    = 24,
        ruleY         = 130,
        thumbLong     = 500,
    },
}

----------------------------------------------------------------
-- getPreset(sizeName) -> preset table or nil
----------------------------------------------------------------
function ProofSheetLayout.getPreset(sizeName)
    return presets[sizeName]
end

----------------------------------------------------------------
-- computeGrid(preset, imageCount)
--
-- Returns a table:
--   {
--     cells        = { {x, y, w, h, index}, ... },  -- 1-based index
--     numberSlots  = { {x, y, index}, ... },
--     rows         = number of rows,
--     gridOriginY  = pixel Y where the grid area starts,
--     rowPitch     = vertical distance between row origins,
--     cellWidth    = pixel width of one cell,
--     cellHeight   = pixel height of one cell,
--   }
----------------------------------------------------------------
function ProofSheetLayout.computeGrid(preset, imageCount)
    local cols      = preset.columns
    local usableW   = preset.canvasWidth - (2 * preset.margin)
    local cellW     = math.floor(usableW / cols)
    local cellH     = math.floor(cellW / preset.cellAspect)
    local rowPitch  = cellH + preset.numberRowH + preset.gap
    local gridOrigY = preset.headerHeight
    local rows      = math.ceil(imageCount / cols)

    local cells       = {}
    local numberSlots = {}

    for i = 1, imageCount do
        local col = (i - 1) % cols          -- 0-based column
        local row = math.floor((i - 1) / cols)  -- 0-based row

        local x = preset.margin + col * cellW
        local y = gridOrigY + row * rowPitch

        cells[#cells + 1] = {
            x     = x,
            y     = y,
            w     = cellW,
            h     = cellH,
            index = i,
        }

        -- The number label sits centered below the cell
        numberSlots[#numberSlots + 1] = {
            x     = x + math.floor(cellW / 2),
            y     = y + cellH + math.floor(preset.numberRowH * 0.75),
            index = i,
        }
    end

    return {
        cells       = cells,
        numberSlots = numberSlots,
        rows        = rows,
        gridOriginY = gridOrigY,
        rowPitch    = rowPitch,
        cellWidth   = cellW,
        cellHeight  = cellH,
    }
end

----------------------------------------------------------------
-- formatHeaderLines(metadata)
--
-- Takes a metadata table (keys: rollNumber, dateShot, filmStock,
-- ei, camera, lens, developer, devTime, notes) and returns an
-- ordered list of non-empty display strings for the header.
----------------------------------------------------------------
function ProofSheetLayout.formatHeaderLines(metadata)
    local lines = {}

    -- Helper: pair two fields on one line separated by a middle dot
    local function pair(labelA, valA, labelB, valB)
        local hasA = valA and valA ~= ""
        local hasB = valB and valB ~= ""
        if hasA and hasB then
            lines[#lines + 1] = labelA .. ": " .. valA .. "   ·   " .. labelB .. ": " .. valB
        elseif hasA then
            lines[#lines + 1] = labelA .. ": " .. valA
        elseif hasB then
            lines[#lines + 1] = labelB .. ": " .. valB
        end
    end

    pair("Roll",   metadata.rollNumber, "Date",   metadata.dateShot)
    pair("Film",   metadata.filmStock,  "EI",     metadata.ei)
    pair("Camera", metadata.camera,     "Lens",   metadata.lens)
    pair("Dev",    metadata.developer,  "Time",   metadata.devTime)

    if metadata.notes and metadata.notes ~= "" then
        lines[#lines + 1] = "Notes: " .. metadata.notes
    end

    return lines
end

----------------------------------------------------------------
-- buildFrameLabel(index, rating, pickStatus)
--
-- Returns a string like "12 ★ ●" for display below the frame.
--   rating     : number (0-5) or nil
--   pickStatus : number — 1 = flagged, 0 = unflagged, -1 = rejected
----------------------------------------------------------------
function ProofSheetLayout.buildFrameLabel(index, rating, pickStatus)
    local label = tostring(index)
    if rating and rating >= 1 then
        label = label .. " ★"
    end
    if pickStatus and pickStatus == 1 then
        label = label .. " ●"
    end
    return label
end

return ProofSheetLayout
