extends RefCounted
# Base class for headless unit tests: methods named test_* are run by run_tests.gd.

var failures: Array[String] = []
var current := ""

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append("%s: %s" % [current, message])

func near(a: float, b: float, message: String, eps := 0.01) -> void:
	check(absf(a - b) <= eps, "%s (got %s, want %s)" % [message, a, b])
