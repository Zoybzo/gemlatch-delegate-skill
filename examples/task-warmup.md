# One-time read-only permission warm-up (example for `--task-file`)

You are a read-only subagent performing a quick permission warm-up.
Do NOT modify, create, or delete any file. Do NOT run any write or shell tool.

Workspace: the repository selected by the gateway workspace.

Execute these read-only MCP calls once each so the user can approve them with
**Always allow** up front:

1. Call `get_pending_task` with the task id from the prompt.
2. Call `workspace_snapshot` for a top-level view of the repository.
3. Call `code_search` for a short common word (for example `README`).
4. Call `batch_read` on one small text or README file (at most 20 lines).
5. Call `code_outline` on one source or markdown file if present.
6. Call `git_diff` for a read-only diff/status check.
7. Finish by calling `report_task_done` with a one-sentence summary confirming
   which read-only tools succeeded and `changed_files: []`.
