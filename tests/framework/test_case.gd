class_name TestCase
extends RefCounted
## Minimal test base class. Methods starting with "test_" are run by run_tests.gd.

var failures: Array[String] = []
## A test that uses await sets this false at its start and true at its end.
## The runner does not wait for coroutines, so a test that really suspends
## would end early; the runner fails it when the flag is still false.
var finished := true


func check(cond: bool, msg: String = "check failed") -> void:
	if not cond:
		failures.append(msg)


func check_eq(a: Variant, b: Variant, msg: String = "") -> void:
	if a != b:
		failures.append("%s expected %s == %s" % [msg, str(a), str(b)])
