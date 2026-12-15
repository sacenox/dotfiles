#!/usr/bin/env python3
import datetime
import json
import os
import re
import sys

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")

PALETTE = {
	"fg": "38;2;228;226;221",
	"muted": "38;2;143;140;134",
	"faint": "38;2;84;82;77",
	"accent": "38;2;224;164;88",
	"danger": "38;2;217;107;107",
}

ACTIVE_STATES = {"working", "tool_use", "reviewing", "authenticating", "initializing"}


def style(text, role, bold=False, plain=False):
	if plain or not text:
		return text
	code = PALETTE[role]
	prefix = f"1;{code}" if bold else code
	return f"\x1b[{prefix}m{text}\x1b[0m"


def visible_len(text):
	return len(ANSI_RE.sub("", text))


def human_tokens(count):
	if count >= 1_000_000:
		return f"{count / 1_000_000:.1f}m"
	if count >= 1_000:
		return f"{count / 1_000:.0f}k" if count >= 10_000 else f"{count / 1_000:.1f}k"
	return str(int(count))


def human_duration(seconds):
	seconds = int(seconds)
	if seconds < 60:
		return f"{seconds}s"
	minutes = seconds // 60
	hours, rem_min = divmod(minutes, 60)
	if hours >= 24:
		days, rem_hr = divmod(hours, 24)
		return f"{days}d{rem_hr}h" if rem_hr else f"{days}d"
	if hours > 0:
		return f"{hours}h{rem_min}m" if rem_min else f"{hours}h"
	return f"{minutes}m"


def read_git_branch(path):
	if not path:
		return ""
	cur = os.path.abspath(path)
	while True:
		dot_git = os.path.join(cur, ".git")
		if os.path.isdir(dot_git):
			head_path = os.path.join(dot_git, "HEAD")
		elif os.path.isfile(dot_git):
			try:
				with open(dot_git, "r", encoding="utf-8") as f:
					line = f.read().strip()
			except OSError:
				return ""
			if not line.startswith("gitdir:"):
				return ""
			gitdir = line[7:].strip()
			if not os.path.isabs(gitdir):
				gitdir = os.path.normpath(os.path.join(cur, gitdir))
			head_path = os.path.join(gitdir, "HEAD")
		else:
			parent = os.path.dirname(cur)
			if parent == cur:
				return ""
			cur = parent
			continue
		try:
			with open(head_path, "r", encoding="utf-8") as f:
				head = f.read().strip()
		except OSError:
			return ""
		if head.startswith("ref: refs/heads/"):
			return head[16:]
		if head.startswith("ref: "):
			return head[5:].rsplit("/", 1)[-1]
		return head[:7]


def bar(fraction, width, fill_role, plain):
	clamped = max(0.0, min(1.0, fraction))
	filled = round(clamped * width)
	if clamped > 0 and filled == 0:
		filled = 1
	empty = width - filled
	return style("━" * filled, fill_role, plain=plain) + style("─" * empty, "faint", plain=plain)


def reset_seconds(bucket):
	sec = bucket.get("reset_in_seconds")
	if isinstance(sec, (int, float)) and sec > 0:
		return int(sec)
	raw = bucket.get("reset_time")
	if not isinstance(raw, str) or not raw or raw.startswith("1970-01-01"):
		return 0
	try:
		dt = datetime.datetime.fromisoformat(raw.replace("Z", "+00:00"))
		now = datetime.datetime.now(datetime.timezone.utc)
		diff = int((dt - now).total_seconds())
		return max(0, diff)
	except ValueError:
		return 0


def pick_quota_buckets(quota, model_name):
	if not isinstance(quota, dict) or not quota:
		return []
	lower = model_name.lower()
	is_3p = any(k in lower for k in ("claude", "gpt", "opus", "sonnet", "haiku", "o1", "o3", "o4"))
	preferred = [("3p-5h", "5h"), ("3p-weekly", "wk")] if is_3p else [("gemini-5h", "5h"), ("gemini-weekly", "wk")]
	picked = []
	for key, label in preferred:
		bucket = quota.get(key)
		if isinstance(bucket, dict) and not bucket.get("disabled") and "remaining_fraction" in bucket:
			picked.append((label, bucket))
	if picked:
		return picked
	for key, bucket in sorted(quota.items()):
		if isinstance(bucket, dict) and not bucket.get("disabled") and "remaining_fraction" in bucket:
			label = "5h" if "5h" in key else ("wk" if "week" in key else key)
			picked.append((label, bucket))
		if len(picked) == 2:
			break
	return picked


def format_model(model):
	if not isinstance(model, dict):
		return "", ""
	name = (model.get("display_name") or model.get("id") or "").strip()
	effort = (model.get("effort") or "").strip()
	if effort and effort.lower() in name.lower():
		effort = ""
	return name, effort


def context_tokens(ctx):
	cur = ctx.get("current_usage")
	if isinstance(cur, dict):
		total = sum(
			cur.get(k, 0) or 0
			for k in ("input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
		)
		if total > 0:
			return total
	size = ctx.get("context_window_size") or 0
	pct = ctx.get("used_percentage") or 0
	if size > 0 and pct > 0:
		return int(size * pct / 100.0)
	return (ctx.get("total_input_tokens") or 0) + (ctx.get("total_output_tokens") or 0)


def build_left(data, plain, include_workspace):
	parts = []
	state = data.get("agent_state") or "idle"
	if state == "error":
		dot = style("●", "danger", plain=plain)
	elif state in ACTIVE_STATES:
		dot = style("●", "accent", plain=plain)
	else:
		dot = style("○", "faint", plain=plain)

	model_name, effort = format_model(data.get("model"))
	if model_name:
		chunk = f"{dot} {style(model_name, 'fg', bold=True, plain=plain)}"
		if effort:
			chunk += f" {style(effort, 'muted', plain=plain)}"
		parts.append(chunk)
	else:
		parts.append(dot)

	if include_workspace:
		ws = data.get("workspace") if isinstance(data.get("workspace"), dict) else {}
		cwd = ws.get("current_dir") or data.get("cwd") or ""
		if cwd:
			base = os.path.basename(cwd.rstrip(os.sep)) or cwd
			branch = read_git_branch(cwd)
			loc = style(base, "fg", plain=plain)
			if branch:
				loc += " " + style(branch, "muted", plain=plain)
			parts.append(loc)

	if data.get("tool_confirmation_pending"):
		parts.append(style("confirm", "accent", bold=True, plain=plain))

	vim = data.get("vim")
	if isinstance(vim, dict) and vim.get("mode"):
		parts.append(style(vim["mode"].lower(), "accent", plain=plain))

	cycle_mode = data.get("cycle_mode") or ""
	if cycle_mode == "plan":
		parts.append(style("plan", "accent", plain=plain))
	elif cycle_mode == "auto":
		parts.append(style("auto", "muted", plain=plain))

	sandbox = data.get("sandbox")
	if isinstance(sandbox, dict) and sandbox.get("enabled"):
		parts.append(style("sandbox", "muted", plain=plain))

	subagents = data.get("subagents")
	if isinstance(subagents, list):
		running = sum(1 for s in subagents if isinstance(s, dict) and s.get("status") == "running")
		if running > 0:
			label = "1 agent" if running == 1 else f"{running} agents"
			parts.append(style(label, "accent", plain=plain))

	tasks = data.get("task_count") or 0
	if tasks > 0:
		label = "1 task" if tasks == 1 else f"{tasks} tasks"
		parts.append(style(label, "accent", plain=plain))

	queued = data.get("pending_input_count") or 0
	if queued > 0:
		parts.append(style(f"{queued} queued", "accent", plain=plain))

	return "  ".join(parts)


def build_right(data, plain, show_bars, show_resets, show_tokens, show_cost):
	parts = []
	ctx = data.get("context_window")
	if isinstance(ctx, dict):
		pct = ctx.get("used_percentage")
		if isinstance(pct, (int, float)) and (pct > 0 or ctx.get("current_usage") is not None):
			role = "danger" if pct >= 85 else ("accent" if pct >= 70 else "fg")
			seg = [style("ctx", "muted", plain=plain)]
			if show_bars:
				seg.append(bar(pct / 100.0, 5, role, plain))
			seg.append(style(f"{round(pct)}%", role, bold=(role != "fg"), plain=plain))
			if show_tokens:
				toks = context_tokens(ctx)
				if toks > 0:
					seg.append(style(human_tokens(toks), "muted", plain=plain))
			parts.append(" ".join(seg))

	model_name, _ = format_model(data.get("model"))
	for label, bucket in pick_quota_buckets(data.get("quota"), model_name):
		used = 1.0 - max(0.0, min(1.0, float(bucket["remaining_fraction"])))
		pct = round(used * 100)
		role = "danger" if pct >= 85 else ("accent" if pct >= 70 else "fg")
		seg = [style(label, "muted", plain=plain)]
		if show_bars:
			seg.append(bar(used, 5, role, plain))
		seg.append(style(f"{pct}%", role, bold=(role != "fg"), plain=plain))
		if show_resets and used > 0.005:
			sec = reset_seconds(bucket)
			if sec > 0:
				seg.append(style(human_duration(sec), "muted", plain=plain))
		parts.append(" ".join(seg))

	if show_cost:
		cost = data.get("cost")
		if isinstance(cost, dict):
			usd = cost.get("total_usd")
			if isinstance(usd, (int, float)) and usd >= 0.005:
				parts.append(style(f"${usd:.2f}", "muted", plain=plain))

	return "  ".join(parts)


def render(data, plain):
	raw_width = data.get("terminal_width")
	width = max(40, raw_width - 2) if isinstance(raw_width, int) and raw_width > 0 else 98

	variants = [
		(True, True, True, True, True),
		(True, True, True, True, False),
		(True, True, True, False, False),
		(True, True, False, False, False),
		(True, False, False, False, False),
		(False, False, False, False, False),
	]

	left = ""
	right = ""
	for inc_ws, bars, resets, toks, cost in variants:
		left = build_left(data, plain, inc_ws)
		right = build_right(data, plain, bars, resets, toks, cost)
		if not right:
			return left
		if visible_len(left) + 2 + visible_len(right) <= width:
			gap = width - visible_len(left) - visible_len(right)
			return left + (" " * gap) + right

	return f"{left}  {right}"


def main():
	plain = bool(os.environ.get("NO_COLOR"))
	raw = sys.stdin.read().strip()
	if not raw:
		return
	try:
		data = json.loads(raw)
	except json.JSONDecodeError:
		return
	if not isinstance(data, dict):
		return
	out = render(data, plain)
	if out:
		sys.stdout.write(out + "\n")


if __name__ == "__main__":
	main()
