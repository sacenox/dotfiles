#!/bin/bash
i=$(cat)
IFS=$'\x1f' read -r d m c h w tw < <(
	jq -r '
		def pick(p; suf):
			if .quota["\(p)-\(suf)"] != null then
				(.quota["\(p)-\(suf)"] | if (.disabled | not) and .remaining_fraction != null then . else null end)
			else
				((.quota // {}) | to_entries | map(select((.key | endswith(suf)) and (.value.disabled | not) and .value.remaining_fraction != null) | .value)[0])
			end;
		def pct:
			if . == null then ""
			else ((1 - .remaining_fraction) * 100 | round | if . < 0 then 0 elif . > 100 then 100 else . end | tostring)
			end;
		(.model.display_name // .model.id // "") as $m
		| (if ($m | test("^(Claude|GPT|OpenAI|o[134])"; "i")) then "3p" else "gemini" end) as $p
		| [
			(.workspace.current_dir // .cwd // ""),
			$m,
			((.context_window.used_percentage // 0) | round | tostring),
			(pick($p; "5h") | pct),
			(pick($p; "weekly") | pct),
			((.terminal_width // 0) | if . > 0 then tostring else "" end)
		] | join("\u001f")
	' <<<"$i"
)
[ "$d" = "$HOME" ] && n="~" || n=${d##*/}
[ -z "$n" ] && [ -n "$d" ] && n="/"
b=
[ -n "$d" ] && b=$(git -C "$d" --no-optional-locks branch --show-current 2>/dev/null)
c=${c:-0}
TEXT='205;214;244' OK='166;173;200' WARN='249;226;175' HOT='243;139;168'
C1='88;91;112' C2='69;71;90' C3='49;50;68' C4='24;24;37' C5='17;17;27'
fg() { local col=$OK; (( $1 >= 50 )) && col=$WARN; (( $1 >= 80 )) && col=$HOT; printf '\e[38;2;%sm' "$col"; }
fit() { if (( ${#1} <= $2 )); then printf %s "$1"; elif (( $2 >= 6 )); then printf '%s…' "${1:0:$(($2 - 1))}"; fi; }
for ((k = 0; k < 5; k++)); do ((k < c / 20)) && bar+=▰ || bar+=▱; done
ctx="󰍛 $(fg "$c")$bar  $c%"; cw=$((10 + ${#c}))
u= uw=0
[ -n "$h" ] && u+="$(fg "$h")󰔟 5h $h%" && uw=$((6 + ${#h}))
[ -n "$w" ] && u+="${u:+  }$(fg "$w")󰃭 wk $w%" && uw=$((uw + (uw ? 2 : 0) + 6 + ${#w}))
room=$((${tw:-${COLUMNS:-200}} - 4 - 2 - (cw + 2)))
[ -n "$u" ] && room=$((room - uw - 3))
(( room >= ${#m} + 5 )) && room=$((room - ${#m} - 5)) || m=
n=$(fit "$n" $((room - 5))); [ -n "$n" ] && room=$((room - ${#n} - 5))
[ -n "$b" ] && b=$(fit "$b" $((room - 5)))
p=
seg() { [ -n "$p" ] && printf '\e[38;2;%s;48;2;%sm' "$p" "$1" || printf '\e[38;2;%sm' "$1"; printf '\e[38;2;%s;48;2;%sm %s ' "$TEXT" "$1" "$2"; p=$1; }
[ -n "$m" ] && seg "$C1" "󰚩 $m"
[ -n "$n" ] && seg "$C2" " $n"
[ -n "$b" ] && seg "$C3" " $b"
seg "$C4" "$ctx"
[ -n "$u" ] && seg "$C5" "$u"
printf '\e[0;38;2;%sm\e[0m\n' "$p"
