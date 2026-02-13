-- ProofSheetDialog.lua
-- Presents the metadata input dialog and collects user settings.
-- Returns a table of user-entered values or nil if cancelled.

local LrDialogs         = import 'LrDialogs'
local LrView            = import 'LrView'
local LrBinding         = import 'LrBinding'
local LrPathUtils       = import 'LrPathUtils'
local LrPrefs           = import 'LrPrefs'
local LrFunctionContext = import 'LrFunctionContext'

local ProofSheetDialog = {}

----------------------------------------------------------------
-- show()
--
-- Returns a table on success:
--   {
--     metadata   = { rollNumber, dateShot, filmStock, ei, camera,
--                    lens, developer, devTime, notes },
--     sizeName   = "8x10" or "4x6",
--     outputDir  = "/path/to/folder",
--   }
--
-- Returns nil if the user cancelled.
----------------------------------------------------------------
function ProofSheetDialog.show()
    local prefs = LrPrefs.prefsForPlugin()

    local defaultDir = prefs.lastOutputDir
    if not defaultDir or defaultDir == "" then
        defaultDir = LrPathUtils.getStandardFilePath("desktop")
    end

    local dialogResult = nil

    LrFunctionContext.callWithContext("proofSheetDialog", function(context)
        local props = LrBinding.makePropertyTable(context)

        -- Initialize default values
        props.rollNumber = ""
        props.dateShot   = ""
        props.filmStock  = ""
        props.ei         = ""
        props.camera     = ""
        props.lens       = ""
        props.developer  = ""
        props.devTime    = ""
        props.notes      = ""
        props.sizeName   = "8x10"
        props.outputDir  = defaultDir or ""

        local f = LrView.osFactory()

        local contents = f:column({
            spacing = f:control_spacing(),
            fill_horizontal = 1,

            f:group_box({
                title = "Film Roll Metadata",
                fill_horizontal = 1,

                f:row({
                    f:static_text({ title = "Roll Number / ID:", width = 120 }),
                    f:edit_field({ value = LrView.bind("rollNumber"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Date Shot:", width = 120 }),
                    f:edit_field({ value = LrView.bind("dateShot"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Film Stock:", width = 120 }),
                    f:edit_field({ value = LrView.bind("filmStock"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "EI / ISO:", width = 120 }),
                    f:edit_field({ value = LrView.bind("ei"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Camera:", width = 120 }),
                    f:edit_field({ value = LrView.bind("camera"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Lens:", width = 120 }),
                    f:edit_field({ value = LrView.bind("lens"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Developer:", width = 120 }),
                    f:edit_field({ value = LrView.bind("developer"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Dev Time / Temp:", width = 120 }),
                    f:edit_field({ value = LrView.bind("devTime"), width_in_chars = 25 }),
                }),
                f:row({
                    f:static_text({ title = "Notes:", width = 120 }),
                    f:edit_field({
                        value = LrView.bind("notes"),
                        width_in_chars = 25,
                        height_in_lines = 2,
                    }),
                }),
            }),

            f:group_box({
                title = "Output Options",
                fill_horizontal = 1,

                f:row({
                    f:static_text({ title = "Output Size:", width = 120 }),
                    f:radio_button({
                        title = "8\u{00D7}10 (203mm \u{00D7} 254mm)",
                        value = LrView.bind("sizeName"),
                        checked_value = "8x10",
                    }),
                    f:radio_button({
                        title = "4\u{00D7}6 Postcard (102mm \u{00D7} 152mm)",
                        value = LrView.bind("sizeName"),
                        checked_value = "4x6",
                    }),
                }),
                f:row({
                    f:static_text({ title = "Save Location:", width = 120 }),
                    f:static_text({
                        title = LrView.bind("outputDir"),
                        width_in_chars = 30,
                        truncation = "middle",
                    }),
                    f:push_button({
                        title = "Browse...",
                        action = function()
                            local folder = LrDialogs.runOpenPanel({
                                title = "Choose Output Folder",
                                canChooseFiles = false,
                                canChooseDirectories = true,
                                allowsMultipleSelection = false,
                            })
                            if folder and #folder > 0 then
                                props.outputDir = folder[1]
                            end
                        end,
                    }),
                }),
            }),
        })

        local result = LrDialogs.presentModalDialog({
            title = "Proof Sheet \u{2014} Metadata",
            resizable = false,
            contents = f:view({
                bind_to_object = props,
                contents,
            }),
            actionVerb = "Generate",
            cancelVerb = "Cancel",
        })

        if result == "ok" then
            -- Persist the output directory for next time
            prefs.lastOutputDir = props.outputDir

            dialogResult = {
                metadata = {
                    rollNumber = props.rollNumber,
                    dateShot   = props.dateShot,
                    filmStock  = props.filmStock,
                    ei         = props.ei,
                    camera     = props.camera,
                    lens       = props.lens,
                    developer  = props.developer,
                    devTime    = props.devTime,
                    notes      = props.notes,
                },
                sizeName  = props.sizeName,
                outputDir = props.outputDir,
            }
        end
    end)

    return dialogResult
end

return ProofSheetDialog
