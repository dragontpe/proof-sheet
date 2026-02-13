-- ProofSheet.lua
-- Main entry point for the Proof Sheet plugin.
-- Triggered via File > Plug-in Extras > Generate Proof Sheet.
-- Orchestrates: validation, dialog, thumbnail export, rendering, cleanup.

local LrApplication     = import 'LrApplication'
local LrDialogs         = import 'LrDialogs'
local LrTasks           = import 'LrTasks'
local LrFileUtils       = import 'LrFileUtils'
local LrPathUtils       = import 'LrPathUtils'
local LrProgressScope   = import 'LrProgressScope'
local LrErrors          = import 'LrErrors'
local LrFunctionContext = import 'LrFunctionContext'

local ProofSheetDialog  = require 'ProofSheetDialog'
local ProofSheetLayout  = require 'ProofSheetLayout'
local ProofSheetRender  = require 'ProofSheetRender'

----------------------------------------------------------------
-- getPlatform / shell helpers
----------------------------------------------------------------

local function getPlatform()
    local sep = package.config:sub(1, 1)
    return sep == '\\' and 'win' or 'mac'
end

local function q(path)
    return '"' .. path .. '"'
end

----------------------------------------------------------------
-- exportThumbnails(photos, thumbSize, tempDir, progressScope)
--
-- Exports each photo as a JPG thumbnail into tempDir.
-- Returns an ordered list of { path, rating, pickStatus }.
----------------------------------------------------------------
local function exportThumbnails(photos, thumbSize, tempDir, progressScope)
    local results = {}
    local catalog = LrApplication.activeCatalog()

    for i, photo in ipairs(photos) do
        if progressScope:isCanceled() then
            LrErrors.throwCanceled()
        end
        progressScope:setPortionComplete(i - 1, #photos)
        progressScope:setCaption(string.format("Exporting thumbnail %d of %d...", i, #photos))

        -- Read pick flag and star rating
        local rating     = photo:getRawMetadata("rating") or 0
        local pickStatus = photo:getRawMetadata("pickStatus") or 0

        -- Export the photo as a temporary JPEG thumbnail.
        -- We use photo:requestJpegThumbnail() which is available in LR SDK 5+.
        -- This is an async callback-based API, so we use a semaphore pattern.
        local thumbPath = LrPathUtils.child(tempDir, string.format("thumb_%04d.jpg", i))
        local success = false

        -- requestJpegThumbnail takes a size and a callback.
        -- The callback receives JPEG data as a string.
        local received = false
        photo:requestJpegThumbnail(thumbSize, function(jpegData, errorMsg)
            if jpegData then
                local file = io.open(thumbPath, "wb")
                if file then
                    file:write(jpegData)
                    file:close()
                    success = true
                end
            end
            received = true
        end)

        -- Wait for the callback to fire (up to 30 seconds)
        local timeout = 30
        local elapsed = 0
        while not received and elapsed < timeout do
            LrTasks.sleep(0.1)
            elapsed = elapsed + 0.1
        end

        if not success then
            -- Fallback: try using the export session approach
            -- If requestJpegThumbnail didn't work, we use a catalog export
            success = exportViaSession(photo, thumbSize, thumbPath, catalog)
        end

        if not success then
            LrErrors.throwUserError(
                "Failed to export thumbnail for image " .. i .. ".\n" ..
                "Please ensure the selected images are accessible."
            )
        end

        results[i] = {
            path       = thumbPath,
            rating     = rating,
            pickStatus = pickStatus,
        }
    end

    progressScope:setPortionComplete(#photos, #photos)
    return results
end

----------------------------------------------------------------
-- exportViaSession(photo, thumbSize, outputPath, catalog)
--
-- Fallback export method using LrExportSession for a single photo.
-- Returns true on success, false on failure.
----------------------------------------------------------------
function exportViaSession(photo, thumbSize, outputPath, catalog)
    local LrExportSession = import 'LrExportSession'

    local exportParams = {
        LR_export_destinationType        = "specificFolder",
        LR_export_destinationPathPrefix  = LrPathUtils.parent(outputPath),
        LR_export_useSubfolder           = false,
        LR_format                        = "JPEG",
        LR_jpeg_quality                  = 0.80,
        LR_size_doConstrain              = true,
        LR_size_maxHeight                = thumbSize,
        LR_size_maxWidth                 = thumbSize,
        LR_size_resizeType               = "longEdge",
        LR_reimportExportedPhoto         = false,
        LR_collisionHandling             = "overwrite",
        LR_tokens                        = "{{image_name}}",
    }

    local ok, err = pcall(function()
        local session = LrExportSession({
            photosToExport  = { photo },
            exportSettings  = exportParams,
        })

        for _, rendition in session:renditions() do
            local rendSuccess, pathOrMsg = rendition:waitForRender()
            if rendSuccess then
                -- Rename to our expected filename if needed
                local renderedPath = pathOrMsg
                if renderedPath ~= outputPath then
                    if LrFileUtils.exists(outputPath) then
                        LrFileUtils.delete(outputPath)
                    end
                    LrFileUtils.move(renderedPath, outputPath)
                end
            end
        end
    end)

    return LrFileUtils.exists(outputPath)
end

----------------------------------------------------------------
-- openInFileBrowser(path)
-- Opens the containing folder in Finder (Mac) or Explorer (Win).
----------------------------------------------------------------
local function openInFileBrowser(path)
    local dir = LrPathUtils.parent(path)
    if getPlatform() == 'mac' then
        LrTasks.execute('open ' .. q(dir))
    else
        LrTasks.execute('explorer ' .. q(dir))
    end
end

----------------------------------------------------------------
-- cleanupTempDir(tempDir)
-- Recursively deletes all files in the temp directory.
----------------------------------------------------------------
local function cleanupTempDir(tempDir)
    pcall(function()
        if LrFileUtils.exists(tempDir) then
            for filePath in LrFileUtils.files(tempDir) do
                pcall(function() LrFileUtils.delete(filePath) end)
            end
            LrFileUtils.delete(tempDir)
        end
    end)
end

----------------------------------------------------------------
-- Main entry point — called when the menu item is selected
----------------------------------------------------------------
LrTasks.startAsyncTask(function()
    LrFunctionContext.callWithContext("ProofSheet", function(context)
        local catalog = LrApplication.activeCatalog()
        local selectedPhotos = catalog:getTargetPhotos()

        -- Step 1 & 2: Validate selection
        if not selectedPhotos or #selectedPhotos == 0 then
            LrDialogs.message(
                "No Images Selected",
                "Please select at least one image in the Library to generate a proof sheet.",
                "warning"
            )
            return
        end

        -- Step 3: Show metadata dialog
        local dialogResult = ProofSheetDialog.show()
        if not dialogResult then
            return  -- User cancelled
        end

        -- Determine thumbnail export size based on output format
        local preset = ProofSheetLayout.getPreset(dialogResult.sizeName)
        if not preset then
            LrDialogs.message("Error", "Unknown output size: " .. dialogResult.sizeName, "critical")
            return
        end
        local thumbSize = preset.thumbLong

        -- Create a temp directory for intermediate files
        local tempDir = LrPathUtils.getStandardFilePath("temp")
        tempDir = LrPathUtils.child(tempDir, "proofsheet_" .. os.date("%Y%m%d%H%M%S"))
        LrFileUtils.createAllDirectories(tempDir)

        -- Ensure cleanup happens even on error
        context:addCleanupHandler(function()
            cleanupTempDir(tempDir)
        end)

        -- Step 4: Export thumbnails with progress
        local progressScope = LrProgressScope({
            title = "Generating Proof Sheet",
            functionContext = context,
        })
        progressScope:setCancelable(true)

        local ok, thumbsOrErr = LrTasks.pcall(function()
            return exportThumbnails(selectedPhotos, thumbSize, tempDir, progressScope)
        end)

        if not ok then
            progressScope:done()
            if type(thumbsOrErr) == "string" and thumbsOrErr:find("canceled") then
                return  -- User cancelled
            end
            LrDialogs.message("Export Error", tostring(thumbsOrErr), "critical")
            return
        end

        local thumbData = thumbsOrErr

        -- Step 5 & 6: Render the proof sheet
        progressScope:setCaption("Composing proof sheet...")

        local renderOk, outputPathOrErr = LrTasks.pcall(function()
            return ProofSheetRender.renderProofSheet({
                thumbPaths = thumbData,
                metadata   = dialogResult.metadata,
                sizeName   = dialogResult.sizeName,
                outputDir  = dialogResult.outputDir,
                tempDir    = tempDir,
                progressFn = function(fraction, message)
                    if progressScope:isCanceled() then
                        LrErrors.throwCanceled()
                    end
                    progressScope:setPortionComplete(fraction, 1.0)
                    progressScope:setCaption(message)
                end,
            })
        end)

        progressScope:done()

        if not renderOk then
            if type(outputPathOrErr) == "string" and outputPathOrErr:find("canceled") then
                return
            end
            LrDialogs.message("Rendering Error", tostring(outputPathOrErr), "critical")
            return
        end

        local outputPath = outputPathOrErr

        -- Step 6 (continued): Success dialog
        local action = LrDialogs.confirm(
            "Proof Sheet Complete",
            "Proof sheet saved to:\n" .. outputPath,
            "Open in Finder",
            "Done"
        )

        if action == "ok" then
            openInFileBrowser(outputPath)
        end

        -- Step 7: Cleanup happens via the context cleanup handler
    end)
end)
