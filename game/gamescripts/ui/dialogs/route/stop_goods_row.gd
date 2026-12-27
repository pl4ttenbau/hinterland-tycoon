## One row of the StopGoodsTable: a good's icon and name, then one LampKey per direction, Unload and
## Load, under the table's "↓ Unload" and "↑ Load" headings. Every good takes exactly one line, so
## nothing wraps however many goods a vehicle may carry.
##
## Built in code like LampKey: the table makes one per good, and a scene per row would only repeat
## these few lines. The keys belong to the table's StopTransferColumns, which read and tick them.
class_name StopGoodsRow extends HBoxContainer

## Width of each direction's key, and of the heading above it, in pixels. The table sizes its
## headings from this, so the columns always line up.
const KEY_WIDTH := 96.0
const ICON_SIZE := Vector2(24, 24)

## The good this row stands for.
var good: StringName
## The keys, by direction.
var unload_key: LampKey
var load_key: LampKey


## The row for `type`.
static func create(type: GoodsType) -> StopGoodsRow:
	var row := StopGoodsRow.new()
	row.name = "Row_%s" % type.key
	row.good = type.key
	row.add_theme_constant_override(&"separation", 8)
	var icon := TextureRect.new()
	icon.texture = InventoryPresentationHelper.icon(type.key)
	icon.custom_minimum_size = ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label := Label.new()
	label.text = type.get_display_text()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	row.unload_key = row._add_key("Unload %s" % type.get_display_text().to_lower())
	row.load_key = row._add_key("Load %s" % type.get_display_text().to_lower())
	return row


## The key for `kind`.
func key_for(kind: RouteAction.Kind) -> LampKey:
	return unload_key if kind == RouteAction.Kind.UNLOAD else load_key


## An unlabelled key of the fixed column width; the heading says what it does, the tooltip too.
func _add_key(tooltip: String) -> LampKey:
	var key := LampKey.create("")
	key.custom_minimum_size.x = KEY_WIDTH
	key.tooltip_text = tooltip
	add_child(key)
	return key
