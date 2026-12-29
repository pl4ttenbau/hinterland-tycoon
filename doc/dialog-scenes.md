# Create a dialog from the default scene

Every dialog inherits [default_dialog.tscn](../scenes/ui/dialogs/default_dialog.tscn). It holds the panel, the
title, the status line and the button row, so all dialogs look and behave the same, and a change there reaches
all of them. Don't build these parts again in a dialog's own scene.

1. In Godot's FileSystem dock, right-click `default_dialog.tscn` and choose **New Inherited Scene**. Rename the root and save the scene under `scenes/ui/dialogs/`.
2. Replace the script on the root with your own (see below). Set **Dialog Key** to a name unique to your dialog. Set **Title Text** for the in-game title and give the inherited **Headline** label the same text, as a preview in the editor. Write titles normally ("Create station"); the label shows them in capitals.
3. Add your controls under **Content**. It stacks its children vertically. Set **Panel → Layout → Custom Minimum Size → X** if you need a wider panel; on a smaller screen it gets narrower by itself. The panel centers itself and grows with the visible content. For a tall dialog with lists, set **Preferred Height** on the root node instead of a minimum height on the panel: on a small screen the dialog then gets lower and the lists scroll. Keep the lists' own minimum heights small for that.
4. **CancelButton** closes the dialog without a result, and so does Escape. Change its **Text** to *Cancel* if the dialog has an OK button. Put more actions under **Buttons**, or, if they belong to one section, into that section's heading.

## Which class to extend

| Class | For |
| --- | --- |
| `ModalGameDialog` | Showing something. Suspends the player controls and shows the cursor. |
| `ConfirmDialog` | A form or a question: the OK button calls `submit()`. |
| `MessageConfirmDialog` | A plain yes/no question. No scene of your own needed, use `create()`. |
| `TextInputDialog` | Asking for one line of text. |

For a `ConfirmDialog`, make **OkButton** visible and name the action on it ("Build platform", not "Yes" or "OK").
The button is already connected. Do the work in `submit()`: return an error to show it in the status line and keep
the dialog open, or `""` to close it. `close_with()` closes with a result:

```gdscript
class_name RenameDialog extends ConfirmDialog

func submit() -> String:
	if %NameField.text.is_empty():
		return "Enter a name."
	close_with(%NameField.text)
	return ""
```

Instantiate the scene from your action handler, connect its `closed(result)` signal if you need the result, and
add it to the game tree. For something clicked in the world use `GameDialog.open()`, which does nothing while
another dialog is open. The result is `null` when the player cancels.

## Shared parts

- **Messages:** `show_status(message, tone)` for errors, results and hints, `clear_status()` to hide the line.
- **Section headings:** `SectionHeader`, an HBoxContainer with a title. Buttons added to it sit on the same row, next to what they act on.
- **Tables:** extend `DataTable` and say what the columns and rows are. It keeps the selection when it redraws and sorts when a column header is clicked. Rows are kept and only changed where something is different, stay in place under the mouse, and the wheel glides (`GLIDE_SECONDS`). Too wide? Two lines in a cell (`two_lines()`), cut off by `_cuts_off()`: [VehicleList](../game/gamescripts/ui/dialogs/lines/vehicle_list.gd), [LineList](../game/gamescripts/ui/dialogs/lines/line_list.gd). See [TownList](../game/gamescripts/ui/dialogs/towns/town_list.gd).
- **Buttons:** the theme variations `PrimaryButton` for the main action, `DangerButton` for removing something, `ManagementButton` for everything else.
- **Colors and font sizes** come from the theme. Avoid overrides in the scene.

See [RouteDialog](../scenes/ui/dialogs/route/route_dialog.tscn) for a working example with tabs and extra footer buttons. For tabbed dialogs with wrapping text, leave **Use Hidden Tabs for Min Size** off so the active tab determines the panel height.
