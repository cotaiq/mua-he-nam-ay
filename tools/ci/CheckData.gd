extends SceneTree
# CheckData: the CI `data` job (TECH-PLAN §8.1 step 2, ADR-03 tier 1 item 2).
# DataStore.problems() is the one place that knows what every JSON table under
# res://assets/data/ must satisfy, so a broken table has to fail the build here,
# before C/D/E/F start writing content on top of it.
#
# It runs on its own instead of inside tests/run_tests.gd so that a content
# mistake is reported by a job named `data`, not lost among 1.114 unit tests.
# Output contract (read by the `data` job - keep the wording):
#   DATA PROBLEM: <text>                 one per problem
#   DATA CHECK: <n> tables, problems: <m>
# Usage: godot --headless --path . --script res://tools/ci/CheckData.gd

const DataStore = preload("res://game/core/DataStore.gd")


func _init() -> void:
	var problems: Array = DataStore.problems()
	for p in problems:
		print("DATA PROBLEM: ", p)
	print("DATA CHECK: %d tables, problems: %d" % [DataStore.names().size(), problems.size()])
	quit(1 if problems.size() > 0 else 0)
