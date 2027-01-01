DROP TABLE IF EXISTS quality_scan_source;
DROP TABLE IF EXISTS quality_source;

DROP INDEX IF EXISTS idx_ci_check_run;
DROP INDEX IF EXISTS idx_test_suite_run;
DROP INDEX IF EXISTS idx_coverage_file_run;

CREATE INDEX IF NOT EXISTS idx_quality_scan_repo_branch_completed
  ON quality_scan (repo, branch, completed_at DESC)
  WHERE status = 'complete';
