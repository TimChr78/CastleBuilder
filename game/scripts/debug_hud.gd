extends CanvasLayer
## Clean, atmospheric builder HUD for Keepwright.
##
## Track 1C layout: a compact slate-glass castle header card in the top-left
## with a collapsible menu (castles, style, site, cutaway, session tools,
## structural findings and a nested dev-stats foldout), plus a centred floating
## architectural dock at the bottom carrying the tool row and build playback.
##
## The public surface (signals, method names and semantics) is unchanged from the
## earlier developer wall so `main.gd` and the headless tests keep working.

signal build_front_changed(value: float)
signal playing_changed(playing: bool)
signal speed_requested(multiplier: float)
signal timelapse_requested()
signal mute_toggled(muted: bool)
signal mode_requested(mode: String)
signal style_requested(style_id: String)
signal site_requested(site_id: String)
signal tool_requested(tool: String)
signal fix_requested(fix_json: String)
signal undo_requested()
signal save_requested()
signal load_requested()
signal cutaway_mode_requested(mode: int)
signal cutaway_position_changed(position: float)
signal terrain_tool_requested(kind: String)
signal photo_requested()
signal season_requested(season_name: String)
signal codex_requested()
signal commissions_requested()
signal settings_requested()
signal coplay_requested()

const REFRESH_INTERVAL := 0.25
const MAX_ASSESSMENT_FINDINGS := 3

const HEADER_WIDTH := 310.0
const HEADER_MAX_WIDTH := 348.0
const MENU_MAX_HEIGHT := 560.0
const DOCK_MARGIN := 14.0
const PANEL_MARGIN := 12.0

const SLATE_BG := Color(0.055, 0.068, 0.082, 0.90)
const DOCK_BG := Color(0.048, 0.058, 0.070, 0.88)
const PILL_BG := Color(0.10, 0.115, 0.132, 0.96)
const CHIP_BG := Color(0.115, 0.130, 0.150, 0.92)
const CHIP_HOVER := Color(0.17, 0.185, 0.20, 0.96)
const GOLD := Color(0.80, 0.65, 0.36, 0.58)
const GOLD_SOFT := Color(0.80, 0.65, 0.36, 0.30)
const GOLD_TEXT := Color(0.96, 0.90, 0.74)
const AMBER := Color(0.98, 0.76, 0.34)
const AMBER_FILL := Color(0.34, 0.24, 0.08, 0.94)
const TEXT := Color(0.86, 0.89, 0.87)
const MUTED := Color(0.60, 0.65, 0.62)
const DIM := Color(0.47, 0.52, 0.50)
const GOOD := Color(0.62, 0.88, 0.54)
const BAD := Color(1.0, 0.55, 0.42)
const WARN := Color(0.96, 0.78, 0.36)
const COOL := Color(0.72, 0.80, 0.89)
## Muted-light tool status line: readable without competing with the castle.
const TOOL_STATUS_TEXT := Color(0.78, 0.83, 0.88)
## Quiet slate-blue used for playback/speed toggles so amber stays reserved for
## the active build tool.
const SLATE := Color(0.55, 0.68, 0.82)
const SLATE_FILL := Color(0.17, 0.24, 0.32, 0.94)
const SLATE_BORDER := Color(0.36, 0.44, 0.52, 0.58)

const CASTLE_ENTRIES := [
	["bohus", "Bohus Fortress"],
	["trakai", "Trakai Castle"],
	["m1", "M1 Edwardian"],
	["m2", "M2 Baltic"],
	["showcase", "M0a"],
	["m0b", "M0b"],
	["stress", "200k"],
]
const STYLE_ENTRIES := [
	["nordic_granite", "Nordic Granite"],
	["edwardian_welsh", "Welsh Stone"],
	["baltic_brick", "Baltic Brick"],
]
const SITE_ENTRIES := [
	["bohus_bagaholmen", "Bagaholmen"],
	["trakai_island", "Trakai (Lake Galvė)"],
	["m0a_promontory", "Promontory"],
	["coastal_headland", "Headland"],
	["lake_island", "Lake Island"],
]

var _fps_label: Label
var _render_label: Label
var _scene_label: Label
var _hash_label: Label
var _doc_hash_label: Label
var _front_label: Label
var _mode_label: Label
var _warning_label: Label
var _error_label: Label
var _slider: HSlider
var _play_button: Button
var _speed_buttons: Dictionary = {}
var _timelapse_button: Button
var _mute_button: Button
var _season_button: Button
var _visual_season := "summer"
const VISUAL_SEASONS := ["summer", "autumn", "winter"]
var _undo_button: Button
var _save_button: Button
var _load_button: Button
var _tool_status: Label
var _tool_buttons: Dictionary = {}
var _castle_buttons: Dictionary = {}
var _cutaway_buttons: Dictionary = {}
var _cutaway_slider: HSlider
var _cutaway_value_label: Label
var _cutaway_mode := 0
var _assessment_label: Label
var _historian_label: Label
var _assessment_findings: VBoxContainer
var _findings_section: VBoxContainer
var _findings_header: Label
var _style_buttons: Dictionary = {}
var _site_buttons: Dictionary = {}
var _cutaway_slider_row: HBoxContainer

var _header_card: Panel
var _header_vbox: VBoxContainer
var _menu_toggle: Button
var _menu_drawer: VBoxContainer
var _menu_scroll: ScrollContainer
var _menu_content: VBoxContainer
var _score_pill: PanelContainer
var _dev_toggle: Button
var _dev_panel: VBoxContainer
var _dock: Panel
var _dock_content: VBoxContainer

var _playing := false
var _speed_multiplier := 1.0
var _timelapse_active := false
var _muted := false
var _refresh_timer := 0.0


func _ready() -> void:
	# Keep the HUD below AgentPanel (20), PhotoMode (30) and CodexPanel (40) so
	# the modal codex always draws in front of every HUD (M3.1 H4).
	layer = 10
	_build_ui()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_update_hud_size)
	_update_hud_size.call_deferred()


func _process(delta: float) -> void:
	# Playback is advanced by main.gd so it can hold at 1.0 instead of wrapping.
	_refresh_timer += delta
	if _refresh_timer >= REFRESH_INTERVAL:
		_refresh_timer = 0.0
		_refresh_render_stats()


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------


func _build_ui() -> void:
	var root := Control.new()
	root.name = "HudRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_build_header(root)
	_build_dock(root)


## Top-left castle card: title + mode, always-visible score pill, one-line tool
## status, and the collapsible drawer with all the secondary controls.
func _build_header(root: Control) -> void:
	var card := Panel.new()
	card.name = "HeaderCard"
	card.position = Vector2(14.0, 14.0)
	card.size = Vector2(HEADER_WIDTH, 132.0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", _glass_style(SLATE_BG, GOLD, 12))
	root.add_child(card)
	_header_card = card

	var margin := MarginContainer.new()
	margin.name = "HeaderMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(PANEL_MARGIN))
	margin.add_theme_constant_override("margin_right", int(PANEL_MARGIN))
	margin.add_theme_constant_override("margin_top", int(PANEL_MARGIN))
	margin.add_theme_constant_override("margin_bottom", int(PANEL_MARGIN))
	card.add_child(margin)

	var column := VBoxContainer.new()
	column.name = "HeaderColumn"
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	_header_vbox = column

	# Title row: KEEPWRIGHT + active castle/mode subtitle + Menu toggle.
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 7)
	column.add_child(title_row)

	var title := Label.new()
	title.text = "KEEPWRIGHT"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", GOLD_TEXT)
	title_row.add_child(title)

	_mode_label = Label.new()
	_mode_label.text = "M1 Edwardian"
	_mode_label.add_theme_font_size_override("font_size", 10)
	_mode_label.add_theme_color_override("font_color", MUTED)
	_mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mode_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mode_label.clip_text = true
	title_row.add_child(_mode_label)

	_menu_toggle = _make_chip("Menu ▸", true)
	_menu_toggle.toggle_mode = true
	_menu_toggle.tooltip_text = "Show the castle, style, site and session tools"
	_menu_toggle.toggled.connect(_on_menu_toggled)
	title_row.add_child(_menu_toggle)

	# Always-visible score strip: two matching compact chips (structure and
	# historian) inside a transparent, clickable frame that opens the menu.
	var pill := PanelContainer.new()
	pill.name = "ScorePill"
	pill.custom_minimum_size = Vector2(0.0, 26.0)
	pill.mouse_filter = Control.MOUSE_FILTER_STOP
	pill.tooltip_text = "Structure and historian scores — click to open the builder menu"
	pill.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	pill.gui_input.connect(_on_score_pill_input)
	column.add_child(pill)
	_score_pill = pill

	var score_row := HBoxContainer.new()
	score_row.add_theme_constant_override("separation", 6)
	pill.add_child(score_row)

	_assessment_label = Label.new()
	_assessment_label.text = "Structure —"
	_assessment_label.add_theme_font_size_override("font_size", 11)
	_assessment_label.add_theme_color_override("font_color", GOOD)
	_apply_score_chip(_assessment_label, GOOD)
	score_row.add_child(_assessment_label)

	_historian_label = Label.new()
	_historian_label.text = "Historian —"
	_historian_label.add_theme_font_size_override("font_size", 11)
	_historian_label.add_theme_color_override("font_color", COOL)
	_apply_score_chip(_historian_label, COOL)
	# Wide enough that "Historian 98" never ellipsises beside the structure chip.
	_historian_label.custom_minimum_size = Vector2(104.0, 26.0)
	_historian_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	score_row.add_child(_historian_label)

	# One-line tool status / error toast directly under the score chips.
	_tool_status = Label.new()
	_tool_status.text = "View · orbit the site"
	_tool_status.add_theme_font_size_override("font_size", 11)
	_tool_status.add_theme_color_override("font_color", TOOL_STATUS_TEXT)
	_tool_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_tool_status.clip_text = true
	column.add_child(_tool_status)

	_warning_label = Label.new()
	_warning_label.add_theme_color_override("font_color", WARN)
	_warning_label.add_theme_font_size_override("font_size", 10)
	_warning_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_warning_label.clip_text = true
	_warning_label.visible = false
	column.add_child(_warning_label)

	_error_label = Label.new()
	_error_label.add_theme_color_override("font_color", BAD)
	_error_label.add_theme_font_size_override("font_size", 10)
	_error_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_error_label.clip_text = true
	_error_label.visible = false
	column.add_child(_error_label)

	# Collapsible menu drawer (starts collapsed so the view is wide open).
	_menu_drawer = VBoxContainer.new()
	_menu_drawer.name = "MenuDrawer"
	_menu_drawer.add_theme_constant_override("separation", 6)
	_menu_drawer.visible = false
	column.add_child(_menu_drawer)

	_menu_scroll = ScrollContainer.new()
	_menu_scroll.name = "MenuScroll"
	_menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_menu_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_menu_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_drawer.add_child(_menu_scroll)

	_menu_content = VBoxContainer.new()
	_menu_content.name = "MenuContent"
	_menu_content.add_theme_constant_override("separation", 5)
	_menu_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_scroll.add_child(_menu_content)

	_build_castle_section()
	_build_style_section()
	_build_site_section()
	_build_cutaway_section()
	_build_session_section()
	_build_findings_section()
	_build_dev_section()


func _build_castle_section() -> void:
	_menu_content.add_child(_section_label("CASTLES"))
	var grid := _make_grid(3)
	_menu_content.add_child(grid)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	for entry in CASTLE_ENTRIES:
		var mode_id: String = entry[0]
		var button := _make_grid_chip(entry[1])
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_on_castle_pressed.bind(mode_id))
		grid.add_child(button)
		_castle_buttons[mode_id] = button


func _build_style_section() -> void:
	_menu_content.add_child(_section_label("STYLE"))
	var grid := _make_grid(3)
	_menu_content.add_child(grid)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	for entry in STYLE_ENTRIES:
		var style_id: String = entry[0]
		var button := _make_grid_chip(entry[1])
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_on_style_pressed.bind(style_id))
		grid.add_child(button)
		_style_buttons[style_id] = button


func _build_site_section() -> void:
	_menu_content.add_child(_section_label("SITE"))
	var grid := _make_grid(2)
	_menu_content.add_child(grid)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	for entry in SITE_ENTRIES:
		var site_id: String = entry[0]
		var button := _make_grid_chip(entry[1])
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_on_site_pressed.bind(site_id))
		grid.add_child(button)
		_site_buttons[site_id] = button


func _build_cutaway_section() -> void:
	_menu_content.add_child(_section_label("CUTAWAY"))
	var grid := _make_grid(4)
	_menu_content.add_child(grid)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	for entry in [[0, "Off"], [1, "Storey"], [2, "Sec X"], [3, "Sec Z"]]:
		var mode: int = entry[0]
		var button := _make_grid_chip(entry[1])
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_on_cutaway_mode_pressed.bind(mode))
		grid.add_child(button)
		_cutaway_buttons[mode] = button
	_cutaway_buttons[0].set_pressed_no_signal(true)

	var slider_row := HBoxContainer.new()
	slider_row.add_theme_constant_override("separation", 8)
	_menu_content.add_child(slider_row)
	_cutaway_slider_row = slider_row

	var plane_label := Label.new()
	plane_label.text = "Cut plane"
	plane_label.add_theme_font_size_override("font_size", 10)
	plane_label.add_theme_color_override("font_color", DIM)
	plane_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	slider_row.add_child(plane_label)

	_cutaway_slider = HSlider.new()
	_cutaway_slider.min_value = -2.0
	_cutaway_slider.max_value = 24.0
	_cutaway_slider.step = 0.05
	_cutaway_slider.value = 6.0
	_cutaway_slider.editable = false
	_cutaway_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cutaway_slider.custom_minimum_size = Vector2(140.0, 0.0)
	_cutaway_slider.focus_mode = Control.FOCUS_NONE
	_cutaway_slider.value_changed.connect(_on_cutaway_slider_changed)
	slider_row.add_child(_cutaway_slider)

	_cutaway_value_label = _make_stat_label("Cut —")
	_cutaway_value_label.custom_minimum_size = Vector2(58.0, 0.0)
	_cutaway_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider_row.add_child(_cutaway_value_label)
	# Dim the whole plane row while the cutaway is Off.
	slider_row.modulate.a = 0.45


func _build_session_section() -> void:
	_menu_content.add_child(_section_label("SESSION"))
	var grid := _make_grid(3)
	_menu_content.add_child(grid)

	_save_button = _make_grid_chip("Save")
	_save_button.pressed.connect(_on_save_pressed)
	grid.add_child(_save_button)

	_load_button = _make_grid_chip("Load")
	_load_button.pressed.connect(_on_load_pressed)
	grid.add_child(_load_button)

	var photo_button := _make_grid_chip("Photo")
	photo_button.pressed.connect(func() -> void: photo_requested.emit())
	grid.add_child(photo_button)

	var codex_button := _make_grid_chip("Codex")
	codex_button.pressed.connect(func() -> void: codex_requested.emit())
	grid.add_child(codex_button)

	var commissions_button := _make_grid_chip("Commissions")
	commissions_button.pressed.connect(func() -> void: commissions_requested.emit())
	grid.add_child(commissions_button)

	var coplay_button := _make_grid_chip("Co-Play")
	coplay_button.pressed.connect(func() -> void: coplay_requested.emit())
	grid.add_child(coplay_button)

	var settings_button := _make_grid_chip("Settings")
	settings_button.pressed.connect(func() -> void: settings_requested.emit())
	grid.add_child(settings_button)


func _build_findings_section() -> void:
	_findings_section = VBoxContainer.new()
	_findings_section.add_theme_constant_override("separation", 4)
	_findings_section.visible = false
	_menu_content.add_child(_findings_section)

	_findings_header = _section_label("STRUCTURAL FINDINGS")
	_findings_section.add_child(_findings_header)

	_assessment_findings = VBoxContainer.new()
	_assessment_findings.add_theme_constant_override("separation", 3)
	_findings_section.add_child(_assessment_findings)


func _build_dev_section() -> void:
	_dev_toggle = _make_chip("Dev Stats ▸", true)
	_dev_toggle.toggle_mode = true
	_dev_toggle.tooltip_text = "Renderer counters, hashes and controls"
	_dev_toggle.toggled.connect(_on_dev_toggled)
	_menu_content.add_child(_dev_toggle)

	_dev_panel = VBoxContainer.new()
	_dev_panel.add_theme_constant_override("separation", 2)
	_dev_panel.visible = false
	_menu_content.add_child(_dev_panel)

	_fps_label = _make_stat_label("FPS —")
	_render_label = _make_stat_label("Draw calls —   Primitives —   Triangles —")
	_scene_label = _make_stat_label("Blocks —   Chunks —   Tris —")
	_hash_label = _make_stat_label("Layout hash —")
	_doc_hash_label = _make_stat_label("Doc hash —")
	for label in [_fps_label, _render_label, _scene_label, _hash_label, _doc_hash_label]:
		_dev_panel.add_child(label)

	var hint := Label.new()
	hint.text = (
		"RMB / MMB orbit · Shift+drag pan · Wheel zoom\n"
		+ "WASD/Arrows pan · Q/E orbit · R/F tilt · +/- zoom · Home reset\n"
		+ "LMB drag: wall/ditch · LMB click: tower/gatehouse · Ctrl+Z undo\n"
		+ "Raise/Lower/Flatten/Smooth: LMB sculpts ground · P photo · C codex"
	)
	hint.add_theme_font_size_override("font_size", 9)
	hint.add_theme_color_override("font_color", DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dev_panel.add_child(hint)


## Bottom-centre floating architectural dock: tool row plus build playback.
func _build_dock(root: Control) -> void:
	var dock := Panel.new()
	dock.name = "BuildDock"
	dock.mouse_filter = Control.MOUSE_FILTER_STOP
	dock.add_theme_stylebox_override("panel", _glass_style(DOCK_BG, GOLD, 10))
	root.add_child(dock)
	_dock = dock

	var margin := MarginContainer.new()
	margin.name = "DockMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	dock.add_child(margin)

	_dock_content = VBoxContainer.new()
	_dock_content.name = "DockContent"
	_dock_content.add_theme_constant_override("separation", 6)
	margin.add_child(_dock_content)

	_build_tool_row()
	_build_playback_row()


func _build_tool_row() -> void:
	var row := HBoxContainer.new()
	row.name = "ToolRow"
	row.add_theme_constant_override("separation", 4)
	_dock_content.add_child(row)

	var group := ButtonGroup.new()
	group.allow_unpress = false

	# Group 1: View.
	_add_tool_button(row, group, "view", "View", false)
	row.add_child(VSeparator.new())

	# Group 2: build tools.
	for entry in [
		["wall", "Wall"],
		["tower", "Round"],
		["tower_d", "D-Tower"],
		["tower_square", "Square"],
		["gatehouse", "Gatehouse"],
		["keep", "Keep"],
		["hall", "Hall"],
	]:
		_add_tool_button(row, group, entry[0], entry[1], false)
	row.add_child(VSeparator.new())

	# Group 3: ditch and terrain brushes.
	_add_tool_button(row, group, "ditch", "Ditch", false)
	for entry in [
		["raise", "Raise"],
		["lower", "Lower"],
		["flatten", "Flatten"],
		["smooth", "Smooth"],
	]:
		_add_tool_button(row, group, entry[0], entry[1], true)
	row.add_child(VSeparator.new())

	_undo_button = _make_dock_chip("Undo")
	_undo_button.tooltip_text = "Undo the last edit (Ctrl+Z)"
	_undo_button.pressed.connect(_on_undo_pressed)
	row.add_child(_undo_button)

	_tool_buttons["view"].set_pressed_no_signal(true)


func _add_tool_button(
	row: HBoxContainer, group: ButtonGroup, tool_id: String, text: String, terrain: bool
) -> void:
	var button := _make_dock_chip(text)
	button.toggle_mode = true
	button.button_group = group
	button.tooltip_text = text
	if terrain:
		button.pressed.connect(_on_terrain_tool_pressed.bind(tool_id))
	else:
		button.pressed.connect(_on_tool_pressed.bind(tool_id))
	row.add_child(button)
	_tool_buttons[tool_id] = button


func _build_playback_row() -> void:
	var row := HBoxContainer.new()
	row.name = "PlaybackRow"
	row.add_theme_constant_override("separation", 5)
	_dock_content.add_child(row)

	_play_button = _make_dock_chip("Play", 11)
	_play_button.toggle_mode = true
	_play_button.custom_minimum_size = Vector2(58.0, 30.0)
	_play_button.tooltip_text = "Play or pause construction"
	_play_button.toggled.connect(_on_play_toggled)
	_apply_slate_style(_play_button)
	row.add_child(_play_button)

	var build_label := Label.new()
	build_label.text = "Build"
	build_label.add_theme_font_size_override("font_size", 10)
	build_label.add_theme_color_override("font_color", MUTED)
	build_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(build_label)

	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = 1.0
	_slider.step = 0.001
	_slider.value = 1.0
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.custom_minimum_size = Vector2(130.0, 0.0)
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.tooltip_text = "Build front — scrub from 0% to 100%"
	_slider.value_changed.connect(_on_slider_value_changed)
	row.add_child(_slider)

	_front_label = Label.new()
	_front_label.text = "100%"
	_front_label.add_theme_font_size_override("font_size", 10)
	_front_label.add_theme_color_override("font_color", MUTED)
	_front_label.custom_minimum_size = Vector2(34.0, 0.0)
	_front_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_front_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_front_label)

	var speed_group := ButtonGroup.new()
	speed_group.allow_unpress = false
	for entry in [[1.0, "1×"], [4.0, "4×"], [20.0, "20×"], [0.0, "Instant"]]:
		var speed_button := _make_speed_chip(entry[1])
		speed_button.toggle_mode = true
		speed_button.button_group = speed_group
		speed_button.tooltip_text = "%s build speed" % entry[1]
		speed_button.pressed.connect(_on_speed_pressed.bind(entry[0]))
		row.add_child(speed_button)
		_speed_buttons[float(entry[0])] = speed_button
	_speed_buttons[1.0].set_pressed_no_signal(true)

	_timelapse_button = _make_dock_chip("Timelapse", 11)
	_timelapse_button.toggle_mode = true
	_timelapse_button.tooltip_text = "Replay construction from the ground up"
	_timelapse_button.pressed.connect(_on_timelapse_pressed)
	_apply_slate_style(_timelapse_button)
	row.add_child(_timelapse_button)

	_mute_button = _make_dock_chip("Mute", 11)
	_mute_button.toggle_mode = true
	_mute_button.pressed.connect(_on_mute_toggled)
	_apply_slate_style(_mute_button)
	row.add_child(_mute_button)

	_season_button = _make_dock_chip("Summer", 11)
	_season_button.tooltip_text = "Cycle season (Summer / Autumn / Winter)"
	_season_button.pressed.connect(_on_season_button_pressed)
	_apply_slate_style(_season_button)
	row.add_child(_season_button)

	# Photo / Codex / Commissions / Settings are intentionally NOT duplicated
	# here: they live in the top-left Menu drawer's SESSION section, which keeps
	# this dock to tools and playback with generous breathing room.


# ---------------------------------------------------------------------------
# Sizing
# ---------------------------------------------------------------------------


## Fit the header to its content (menu scroll capped at 560 px) and centre the
## floating dock along the bottom edge.
## Sync the main-HUD season chip label without re-emitting.
func set_season(season_name: String) -> void:
	var s := season_name.to_lower()
	if not VISUAL_SEASONS.has(s):
		s = "summer"
	_visual_season = s
	if _season_button != null:
		_season_button.text = s.capitalize()


func _on_season_button_pressed() -> void:
	var idx := VISUAL_SEASONS.find(_visual_season)
	_visual_season = VISUAL_SEASONS[(idx + 1) % VISUAL_SEASONS.size()]
	if _season_button != null:
		_season_button.text = _visual_season.capitalize()
	season_requested.emit(_visual_season)


func _update_hud_size() -> void:
	_fit_menu_scroll()
	if _header_card != null and _header_vbox != null:
		var min_size := _header_vbox.get_combined_minimum_size()
		var width := clampf(min_size.x + PANEL_MARGIN * 2.0, HEADER_WIDTH, HEADER_MAX_WIDTH)
		_header_card.size = Vector2(width, min_size.y + PANEL_MARGIN * 2.0)
	_layout_dock()


func _fit_menu_scroll() -> void:
	if _menu_scroll == null or _menu_content == null or _menu_drawer == null:
		return
	if not _menu_drawer.visible:
		return
	var content_height := _menu_content.get_combined_minimum_size().y
	var height := minf(maxf(content_height, 40.0), MENU_MAX_HEIGHT)
	_menu_scroll.custom_minimum_size = Vector2(0.0, height)


func _layout_dock() -> void:
	if _dock == null or _dock_content == null:
		return
	var viewport_size := Vector2(1280.0, 720.0)
	if get_viewport() != null:
		viewport_size = get_viewport().get_visible_rect().size
	var content_min := _dock_content.get_combined_minimum_size()
	var max_width := maxf(viewport_size.x - DOCK_MARGIN * 2.0, 280.0)
	var width := minf(maxf(content_min.x + 20.0, 360.0), max_width)
	var height := content_min.y + 16.0
	_dock.size = Vector2(width, height)
	_dock.position = Vector2(
		(viewport_size.x - width) * 0.5,
		viewport_size.y - DOCK_MARGIN - height
	)


# ---------------------------------------------------------------------------
# Small theme helpers
# ---------------------------------------------------------------------------


func _glass_style(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	style.shadow_size = 4
	return style


func _chip_style(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := _glass_style(fill, border, radius)
	style.shadow_size = 0
	style.content_margin_left = 7
	style.content_margin_right = 7
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


## Compact pill button used everywhere in the new UI. `compact` tightens the
## padding for the dense menu grids.
func _make_chip(text: String, compact: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 10 if compact else 11)
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	button.add_theme_color_override("font_pressed_color", AMBER)
	button.add_theme_color_override("font_hover_pressed_color", AMBER)
	var radius := 7
	var normal := _chip_style(CHIP_BG, Color(0.30, 0.33, 0.34, 0.55), radius)
	var hover := _chip_style(CHIP_HOVER, GOLD, radius)
	var pressed := _chip_style(AMBER_FILL, AMBER, radius)
	if compact:
		normal.content_margin_left = 5
		normal.content_margin_right = 5
		normal.content_margin_top = 3
		normal.content_margin_bottom = 3
		hover.content_margin_left = 5
		hover.content_margin_right = 5
		hover.content_margin_top = 3
		hover.content_margin_bottom = 3
		pressed.content_margin_left = 5
		pressed.content_margin_right = 5
		pressed.content_margin_top = 3
		pressed.content_margin_bottom = 3
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	return button


## Menu-grid chip: compact text plus equal-width columns so every row lines up
## cleanly in the three- and four-column sections.
func _make_grid_chip(text: String) -> Button:
	var button := _make_chip(text, true)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button


## Compact score chip: the label itself carries the pill background, so the two
## scores read as a matching pair (symmetric padding, equal height).
func _apply_score_chip(label: Label, border: Color) -> void:
	var style := _chip_style(PILL_BG, Color(border.r, border.g, border.b, 0.34), 8)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	label.add_theme_stylebox_override("normal", style)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size = Vector2(0.0, 26.0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Re-pad every state style of an existing chip so dense dock rows can carry a
## uniform 30 px height and 8 px horizontal breathing room.
func _set_chip_metrics(button: Button, horizontal: int, vertical: int) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var style := button.get_theme_stylebox(state)
		if style is StyleBoxFlat:
			var flat := (style as StyleBoxFlat).duplicate() as StyleBoxFlat
			flat.content_margin_left = horizontal
			flat.content_margin_right = horizontal
			flat.content_margin_top = vertical
			flat.content_margin_bottom = vertical
			button.add_theme_stylebox_override(state, flat)


## Large, comfortable dock chip: 30 px tall with a 12 px label.
func _make_dock_chip(text: String, font_size: int = 12) -> Button:
	var button := _make_chip(text, false)
	button.add_theme_font_size_override("font_size", font_size)
	button.custom_minimum_size = Vector2(0.0, 30.0)
	_set_chip_metrics(button, 8, 5)
	return button


## Repaint a chip with the quiet slate-blue highlight used for playback and
## speed toggles, keeping the amber/gold fill exclusively for build tools.
func _apply_slate_style(button: Button) -> void:
	var radius := 7
	var normal := _chip_style(CHIP_BG, SLATE_BORDER, radius)
	var hover := _chip_style(CHIP_HOVER, SLATE, radius)
	var pressed := _chip_style(SLATE_FILL, SLATE, radius)
	for style in [normal, hover, pressed]:
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 5
		style.content_margin_bottom = 5
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", Color(0.94, 0.97, 1.0))
	button.add_theme_color_override("font_pressed_color", Color(0.86, 0.93, 1.0))
	button.add_theme_color_override("font_hover_pressed_color", Color(0.94, 0.98, 1.0))


func _make_speed_chip(text: String) -> Button:
	var button := _make_dock_chip(text, 11)
	button.custom_minimum_size = Vector2(40.0, 30.0)
	_apply_slate_style(button)
	return button


func _make_grid(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return grid


func _section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color(DIM.r, DIM.g, DIM.b, 0.72))
	return label


func _make_stat_label(initial_text: String) -> Label:
	var label := Label.new()
	label.text = initial_text
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color(0.78, 0.82, 0.80))
	label.add_theme_color_override("font_hover_color", TEXT)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	return label


# ---------------------------------------------------------------------------
# Live data
# ---------------------------------------------------------------------------


func _refresh_render_stats() -> void:
	var draw_calls := RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
	)
	# In Godot 4 this counter already reports triangles (not index primitives).
	var primitives := RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME
	)
	if _fps_label != null:
		_fps_label.text = "FPS %d" % Engine.get_frames_per_second()
	if _render_label != null:
		_render_label.text = "Draw calls %s   Primitives %s   Triangles %s" % [
			_format_int(draw_calls),
			_format_int(primitives),
			_format_int(primitives),
		]


func set_scene_stats(
	block_count: int,
	chunk_count: int,
	layout_hash: String,
	triangle_count: int,
	document_hash: String = ""
) -> void:
	if _scene_label != null:
		_scene_label.text = "Blocks %s   Chunks %s   Tris %s" % [
			_format_int(block_count),
			_format_int(chunk_count),
			_format_int(triangle_count),
		]
	if _hash_label != null:
		_hash_label.text = "Layout hash %s" % (
			layout_hash if not layout_hash.is_empty() else "—"
		)
		_hash_label.tooltip_text = layout_hash
	if _doc_hash_label != null:
		_doc_hash_label.text = "Doc hash %s" % (
			document_hash if not document_hash.is_empty() else "—"
		)
		_doc_hash_label.tooltip_text = document_hash


func set_mode_label(mode_name: String) -> void:
	if _mode_label != null:
		_mode_label.text = mode_name
		_mode_label.tooltip_text = mode_name


## Highlight exactly one Castle chip (and release every sibling) without
## re-emitting the pressed signal.
func set_active_castle(mode_id: String) -> void:
	_select_in(_castle_buttons, mode_id)


func _select_in(buttons: Dictionary, active_id: String) -> void:
	for key in buttons:
		var button: Button = buttons[key]
		button.set_pressed_no_signal(str(key) == active_id)


## Compact structural score pill. Passing shows the score; findings are listed
## inside the menu drawer (up to three) with one-click Fix buttons.
func set_assessment(data: Dictionary) -> void:
	if _assessment_label == null or _assessment_findings == null:
		return
	for child in _assessment_findings.get_children():
		_assessment_findings.remove_child(child)
		child.queue_free()

	var score := int(data.get("score", 100))
	var passed := bool(data.get("passed", true))
	var findings: Variant = data.get("findings", [])
	var has_findings := findings is Array and not (findings as Array).is_empty()

	if passed:
		_assessment_label.text = "Structure %d ✓" % score
		_assessment_label.add_theme_color_override("font_color", GOOD)
	else:
		_assessment_label.text = "Structure %d ✗" % score
		_assessment_label.add_theme_color_override("font_color", BAD)

	if _findings_section != null:
		_findings_section.visible = has_findings
	if has_findings and _findings_header != null:
		_findings_header.text = "STRUCTURAL FINDINGS · %d" % (findings as Array).size()

	if not (findings is Array):
		_update_hud_size.call_deferred()
		return
	var shown := 0
	for entry in (findings as Array):
		if shown >= MAX_ASSESSMENT_FINDINGS:
			break
		if not (entry is Dictionary):
			continue
		var finding: Dictionary = entry
		shown += 1

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)

		var message := Label.new()
		var severity_name := str(finding.get("severity", "info"))
		message.text = "%s  %s" % [
			severity_name.to_upper(),
			str(finding.get("message", finding.get("code", ""))),
		]
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		message.custom_minimum_size = Vector2(190.0, 0.0)
		message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		message.add_theme_font_size_override("font_size", 10)
		match severity_name:
			"error":
				message.add_theme_color_override("font_color", BAD)
			"warning":
				message.add_theme_color_override("font_color", WARN)
			_:
				message.add_theme_color_override("font_color", Color(0.78, 0.80, 0.72))
		row.add_child(message)

		if bool(finding.get("has_fix", false)):
			var fix_button := _make_chip("Fix", true)
			fix_button.custom_minimum_size = Vector2(38.0, 0.0)
			fix_button.pressed.connect(
				_on_fix_pressed.bind(str(finding.get("fix_json", "")))
			)
			row.add_child(fix_button)

		_assessment_findings.add_child(row)
	_fit_menu_scroll()
	_update_hud_size.call_deferred()


## Compact historian score in the pill; the full breakdown lives in a tooltip.
func set_historian(data: Dictionary) -> void:
	if _historian_label == null:
		return
	if data.is_empty():
		_historian_label.text = "Historian —"
		_historian_label.tooltip_text = ""
		return
	_historian_label.text = "Historian %d" % int(data.get("overall_score", 0))
	_historian_label.tooltip_text = "Historian %d/100 · Auth %d · Def %d · Dom %d" % [
		int(data.get("overall_score", 0)),
		int(data.get("authenticity_score", 0)),
		int(data.get("defensive_score", 0)),
		int(data.get("domestic_score", 0)),
	]


## Keep the style toggle in sync with the bridge's active pack.
func set_style_selection(style_id: String) -> void:
	_select_in(_style_buttons, style_id)


## Keep the site toggle in sync with the loaded site.
func set_site_selection(site_id: String) -> void:
	_select_in(_site_buttons, site_id)


## Reflect the active dollhouse cutaway mode and enable the plane slider only
## while a cut is active.
func set_cutaway_mode(mode: int) -> void:
	_cutaway_mode = mode
	_select_in(_cutaway_buttons, str(mode))
	if _cutaway_slider != null:
		_cutaway_slider.editable = mode > 0
	if _cutaway_value_label != null:
		_cutaway_value_label.text = "Cut —" if mode == 0 else _format_cutaway_value()
	if _cutaway_slider_row != null:
		_cutaway_slider_row.modulate.a = 1.0 if mode > 0 else 0.45


## Set the slider's usable range and current value without re-emitting, so the
## vertical and horizontal planes can use their own sensible bounds.
func set_cutaway_range(min_value: float, max_value: float, value: float) -> void:
	if _cutaway_slider == null:
		return
	# Changing min/max re-snaps the current value to the step grid and emits
	# value_changed, which would push a stale cut height back into main.gd
	# (Bohus cut at 5.98 m, below the whole castle). Block signals meanwhile.
	_cutaway_slider.set_block_signals(true)
	_cutaway_slider.min_value = min_value
	_cutaway_slider.max_value = max_value
	_cutaway_slider.set_value_no_signal(clampf(value, min_value, max_value))
	_cutaway_slider.set_block_signals(false)
	if _cutaway_value_label != null:
		_cutaway_value_label.text = _format_cutaway_value()


func get_cutaway_mode() -> int:
	return _cutaway_mode


func get_cutaway_position() -> float:
	if _cutaway_slider == null:
		return 0.0
	return _cutaway_slider.value


func set_build_front(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if _slider != null:
		_slider.set_value_no_signal(clamped)
	if _front_label != null:
		_front_label.text = "%d%%" % roundi(clamped * 100.0)


func set_tool_status(text: String) -> void:
	if _tool_status != null:
		_tool_status.text = text
		_tool_status.tooltip_text = text


func set_playing(playing: bool) -> void:
	_playing = playing
	if _play_button != null:
		_play_button.set_pressed_no_signal(playing)
		_play_button.text = "Pause" if playing else "Play"


## Select a construction-speed preset. 0.0 means "Instant" (snap to 1.0).
func set_speed(multiplier: float) -> void:
	_speed_multiplier = multiplier
	var key := float(multiplier)
	if _speed_buttons.has(key):
		var button: Button = _speed_buttons[key]
		button.set_pressed_no_signal(true)


func get_speed_multiplier() -> float:
	return _speed_multiplier


func set_timelapse(active: bool) -> void:
	_timelapse_active = active
	if _timelapse_button != null:
		_timelapse_button.set_pressed_no_signal(active)
		_timelapse_button.text = "Stop Replay" if active else "Timelapse"


func is_timelapse_active() -> bool:
	return _timelapse_active


func set_muted(muted: bool) -> void:
	_muted = muted
	if _mute_button != null:
		_mute_button.set_pressed_no_signal(muted)
		_mute_button.text = "Unmute" if muted else "Mute"


func is_muted() -> bool:
	return _muted


func show_error(message: String) -> void:
	_error_label.text = message
	_error_label.tooltip_text = message
	_error_label.visible = true
	_update_hud_size.call_deferred()


func clear_error() -> void:
	_error_label.text = ""
	_error_label.tooltip_text = ""
	_error_label.visible = false
	_update_hud_size.call_deferred()


func show_warning(message: String) -> void:
	_warning_label.text = message
	_warning_label.tooltip_text = message
	_warning_label.visible = true
	_update_hud_size.call_deferred()


func clear_warning() -> void:
	_warning_label.text = ""
	_warning_label.tooltip_text = ""
	_warning_label.visible = false
	_update_hud_size.call_deferred()


# ---------------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------------


func _on_menu_toggled(pressed: bool) -> void:
	_apply_menu_open(pressed)


func _on_score_pill_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
		_apply_menu_open(not _menu_drawer.visible)


func _apply_menu_open(open: bool) -> void:
	if _menu_toggle != null:
		_menu_toggle.set_pressed_no_signal(open)
		_menu_toggle.text = "Menu ▾" if open else "Menu ▸"
	if _menu_drawer != null:
		_menu_drawer.visible = open
	if _menu_scroll != null:
		_menu_scroll.visible = open
	_update_hud_size.call_deferred()


func _on_dev_toggled(pressed: bool) -> void:
	if _dev_panel != null:
		_dev_panel.visible = pressed
	if _dev_toggle != null:
		_dev_toggle.text = "Dev Stats ▾" if pressed else "Dev Stats ▸"
	_update_hud_size.call_deferred()


func _on_slider_value_changed(value: float) -> void:
	if _front_label != null:
		_front_label.text = "%d%%" % roundi(value * 100.0)
	build_front_changed.emit(value)


func _on_play_toggled(pressed: bool) -> void:
	_playing = pressed
	if _play_button != null:
		_play_button.text = "Pause" if pressed else "Play"
	if pressed and _slider != null and _slider.value >= 0.99:
		_slider.value = 0.0
	playing_changed.emit(pressed)


func _on_speed_pressed(multiplier: float) -> void:
	_speed_multiplier = multiplier
	speed_requested.emit(multiplier)


func _on_timelapse_pressed() -> void:
	timelapse_requested.emit()


func _on_mute_toggled(pressed: bool) -> void:
	_muted = pressed
	if _mute_button != null:
		_mute_button.text = "Unmute" if pressed else "Mute"
	mute_toggled.emit(pressed)


func _on_castle_pressed(mode: String) -> void:
	mode_requested.emit(mode)


func _on_showcase_pressed() -> void:
	mode_requested.emit("showcase")


func _on_m1_pressed() -> void:
	mode_requested.emit("m1")


func _on_m2_pressed() -> void:
	mode_requested.emit("m2")


func _on_style_pressed(style_id: String) -> void:
	style_requested.emit(style_id)


func _on_site_pressed(site_id: String) -> void:
	site_requested.emit(site_id)


func _on_fix_pressed(fix_json: String) -> void:
	if not fix_json.is_empty():
		fix_requested.emit(fix_json)


func _on_m0b_pressed() -> void:
	mode_requested.emit("m0b")


func _on_stress_pressed() -> void:
	mode_requested.emit("stress")


func _on_undo_pressed() -> void:
	undo_requested.emit()


func _on_save_pressed() -> void:
	save_requested.emit()


func _on_load_pressed() -> void:
	load_requested.emit()


func _on_tool_pressed(tool: String) -> void:
	tool_requested.emit(tool)


func _on_terrain_tool_pressed(kind: String) -> void:
	terrain_tool_requested.emit(kind)


func _on_cutaway_mode_pressed(mode: int) -> void:
	cutaway_mode_requested.emit(mode)


func _on_cutaway_slider_changed(value: float) -> void:
	if _cutaway_value_label != null:
		_cutaway_value_label.text = _format_cutaway_value()
	cutaway_position_changed.emit(value)


func _format_cutaway_value() -> String:
	if _cutaway_slider == null:
		return "Cut —"
	return "Cut %.1f m" % _cutaway_slider.value


func _format_int(value: int) -> String:
	var text := str(value)
	var out := ""
	var count := 0
	for i in range(text.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = text[i] + out
		count += 1
	return out
