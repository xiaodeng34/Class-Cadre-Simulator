extends Button

## 存档列表的一行（节点全在 scenes/SaveSlotRow.tscn 里）。
## 职责：填存档名、天数、零食、职位；点行本身 = 选中（高亮由 toggle 主题态负责）；
## 最右侧「删除」只发信号，弹窗和真正删除都在 LoadGame 里做。

## 点了这一行的删除按钮
signal delete_requested(save_name: String)

## 这一行对应的存档名（文件名去掉 .json）
var save_name := ""

@onready var name_label: Label = $Row/NameLabel
@onready var info_label: Label = $Row/InfoLabel
@onready var delete_btn: Button = $Row/DeleteBtn


func _ready() -> void:
	delete_btn.pressed.connect(_on_delete_pressed)


## 必须在 add_child 之后调用（@onready 变量要等 _ready 才就绪）
func setup(data: Dictionary) -> void:
	save_name = str(data.get("name", ""))
	name_label.text = save_name
	info_label.text = "第 %d 周 · 第 %d 天　｜　零食 %d　｜　%s" % [
		int(data.get("week", 1)),
		int(data.get("day", 1)),
		roundi(float(data.get("snacks", 0.0))),
		str(data.get("position", "平民")),
	]


func _on_delete_pressed() -> void:
	delete_requested.emit(save_name)
