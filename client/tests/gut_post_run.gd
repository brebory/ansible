extends GutHookScript


func run() -> void:
	if gut.get_test_count() == 0:
		gut.logger.error("No GUT tests were executed (test_count == 0).")
		set_exit_code(1)
	elif gut.get_fail_count() > 0:
		set_exit_code(1)
