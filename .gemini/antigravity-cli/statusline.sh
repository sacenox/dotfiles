#!/usr/bin/env bash

INPUT=$(cat 2>/dev/null || true)

if ! command -v jq >/dev/null 2>&1; then
  printf 'ctx --   quota --\n'
  exit 0
fi

{
  IFS= read -r MODEL
  IFS= read -r CTX_PCT
  IFS= read -r CTX_USED
  IFS= read -r CTX_SIZE
  IFS= read -r H_PCT
  IFS= read -r H_RESET
  IFS= read -r W_PCT
  IFS= read -r W_RESET
  IFS= read -r COLS
} <<< "$(
  jq -r '
    def valid_bucket:
      type == "object" and ((.disabled // false) | not) and (.remaining_fraction != null);
    def pick($p; $exact; $re):
      (.quota // {}) as $q
      | (
          ($exact | map($q["\($p)-\(.)"] | select(valid_bucket)) | .[0])
          // ($q | to_entries | map(select((.key | startswith("\($p)-")) and (.key | test($re; "i")) and (.value | valid_bucket)) | .value) | .[0])
          // ($q | to_entries | map(select((.key | test($re; "i")) and (.value | valid_bucket)) | .value) | .[0])
        );
    def used_pct:
      if . == null then ""
      else ((1 - .remaining_fraction) * 100 | round | if . < 0 then 0 elif . > 100 then 100 else . end | tostring)
      end;
    def reset_sec:
      if . == null or (.reset_in_seconds // 0) <= 0 then ""
      else (.reset_in_seconds | floor | tostring)
      end;
    def compact_ceiling($raw):
      ($ENV.AGY_CLI_AUTO_COMPACT_OVERRIDE // "" | gsub("^\\s+|\\s+$"; "")) as $s
      | if ($s | test("^[0-9]+(\\.[0-9]+)?%$")) and $raw > 0 then
          (($s[:-1] | tonumber) * $raw / 100 | round)
        elif ($s | test("^[0-9]+(\\.[0-9]+)?[Kk]$")) then
          (($s[:-1] | tonumber) * 1000 | round)
        elif ($s | test("^[0-9]+(\\.[0-9]+)?[Mm]$")) then
          (($s[:-1] | tonumber) * 1000000 | round)
        elif ($s | test("^[0-9]+$")) then
          ($s | tonumber)
        else
          $raw
        end
      | if . <= 0 then $raw
        elif $raw > 0 and . > $raw then $raw
        else .
        end;
    def clean: gsub("[\r\n]+"; " ");

    (.model.display_name // .model.id // "" | clean) as $m
    | (if ($m | test("^(Claude|GPT|OpenAI|o[134])"; "i")) then "3p" else "gemini" end) as $p
    | (.context_window.used_percentage // 0) as $cp
    | (.context_window.context_window_size // 0) as $raw_cs
    | compact_ceiling($raw_cs) as $cs
    | (if $cs > 0 then (($cp * $cs / 100) | round | tostring) else "" end) as $cu
    | pick($p; ["5h", "hourly", "1h"]; "(5h|1h|hour|rolling|session)") as $hb
    | pick($p; ["weekly", "7d"]; "(week|7d)") as $wb
    | [
        $m,
        ($cp | round | if . < 0 then 0 elif . > 100 then 100 else . end | tostring),
        $cu,
        (if $cs > 0 then ($cs | tostring) else "" end),
        ($hb | used_pct),
        ($hb | reset_sec),
        ($wb | used_pct),
        ($wb | reset_sec),
        ((.terminal_width // 0) | if . > 0 then tostring else "" end)
      ]
    | .[]
  ' <<<"$INPUT" 2>/dev/null || printf '\n0\n\n\n\n\n\n\n\n'
)"

CTX_PCT=${CTX_PCT:-0}
COLS=${COLS:-${COLUMNS:-120}}

RST=$'\e[0m'
DIM=$'\e[2m'
GRAY=$'\e[90m'
GREEN=$'\e[32m'
YELLOW=$'\e[33m'
RED=$'\e[31m'
CYAN=$'\e[36m'

color_for() {
  local p=$1
  if (( p >= 80 )); then printf '%s' "$RED"
  elif (( p >= 50 )); then printf '%s' "$YELLOW"
  else printf '%s' "$GREEN"
  fi
}

fmt_tokens() {
  local n=$1
  if (( n >= 1000000 )); then
    local whole=$((n / 1000000)) tenth=$(((n % 1000000) / 100000))
    (( tenth == 0 )) && printf '%dM' "$whole" || printf '%d.%dM' "$whole" "$tenth"
  elif (( n >= 1000 )); then
    printf '%dk' "$(((n + 500) / 1000))"
  else
    printf '%d' "$n"
  fi
}

fmt_dur() {
  local s=$1
  if (( s >= 86400 )); then
    local d=$((s / 86400)) h=$(((s % 86400) / 3600))
    (( h > 0 )) && printf '%dd%dh' "$d" "$h" || printf '%dd' "$d"
  elif (( s >= 3600 )); then
    local h=$((s / 3600)) m=$(((s % 3600) / 60))
    (( m > 0 )) && printf '%dh%dm' "$h" "$m" || printf '%dh' "$h"
  elif (( s >= 60 )); then
    printf '%dm' "$((s / 60))"
  else
    printf '<1m'
  fi
}

make_bar() {
  local pct=$1 width=$2 filled i bar=""
  filled=$(((pct * width + 50) / 100))
  (( pct > 0 && filled == 0 )) && filled=1
  (( filled > width )) && filled=$width
  for ((i = 0; i < filled; i++)); do bar+="━"; done
  printf '%s%s' "$(color_for "$pct")" "$bar"
  if (( filled < width )); then
    bar=""
    for ((i = filled; i < width; i++)); do bar+="─"; done
    printf '%s%s' "$GRAY" "$bar"
  fi
  printf '%s' "$RST"
}

CTX_TOK=""
if [[ -n "$CTX_USED" && -n "$CTX_SIZE" ]]; then
  CTX_TOK="$(fmt_tokens "$CTX_USED")/$(fmt_tokens "$CTX_SIZE")"
fi

H_DUR=""; [[ -n "$H_RESET" ]] && H_DUR="↻$(fmt_dur "$H_RESET")"
W_DUR=""; [[ -n "$W_RESET" ]] && W_DUR="↻$(fmt_dur "$W_RESET")"

BAR_W=10
(( COLS < 70 )) && BAR_W=6
(( COLS < 48 )) && BAR_W=0

SEP="   "
SEP_W=3
if (( COLS < 60 )); then
  SEP="  "
  SEP_W=2
fi

CTX_PLAIN="ctx ${CTX_PCT}%"
(( BAR_W > 0 )) && CTX_PLAIN="ctx $(printf '%*s' "$BAR_W" '') ${CTX_PCT}%"

H_PLAIN=""
[[ -n "$H_PCT" ]] && H_PLAIN="5h ${H_PCT}%"

W_PLAIN=""
[[ -n "$W_PCT" ]] && W_PLAIN="wk ${W_PCT}%"

used_w=${#CTX_PLAIN}
[[ -n "$H_PLAIN" ]] && used_w=$((used_w + SEP_W + ${#H_PLAIN}))
[[ -n "$W_PLAIN" ]] && used_w=$((used_w + SEP_W + ${#W_PLAIN}))
if [[ -z "$H_PLAIN" && -z "$W_PLAIN" ]]; then
  used_w=$((used_w + SEP_W + 8))
fi

budget=$((COLS - 2))

SHOW_DUR=0
dur_extra=0
[[ -n "$H_PLAIN" && -n "$H_DUR" ]] && dur_extra=$((dur_extra + 1 + ${#H_DUR}))
[[ -n "$W_PLAIN" && -n "$W_DUR" ]] && dur_extra=$((dur_extra + 1 + ${#W_DUR}))
if (( dur_extra > 0 && used_w + dur_extra <= budget )); then
  SHOW_DUR=1
  used_w=$((used_w + dur_extra))
fi

SHOW_TOK=0
if [[ -n "$CTX_TOK" ]] && (( used_w + 1 + ${#CTX_TOK} <= budget )); then
  SHOW_TOK=1
  used_w=$((used_w + 1 + ${#CTX_TOK}))
fi

SHOW_MODEL=0
if [[ -n "$MODEL" ]] && (( used_w + SEP_W + ${#MODEL} <= budget )); then
  SHOW_MODEL=1
  used_w=$((used_w + SEP_W + ${#MODEL}))
fi

out=""
add_seg() {
  if [[ -n "$out" ]]; then
    out+="${SEP}$1"
  else
    out+="$1"
  fi
}

ctx_seg="${DIM}ctx${RST} "
if (( BAR_W > 0 )); then
  ctx_seg+="$(make_bar "$CTX_PCT" "$BAR_W") "
fi
ctx_seg+="$(color_for "$CTX_PCT")${CTX_PCT}%${RST}"
(( SHOW_TOK )) && ctx_seg+=" ${GRAY}${CTX_TOK}${RST}"
add_seg "$ctx_seg"

if [[ -n "$H_PCT" ]]; then
  h_seg="${DIM}5h${RST} $(color_for "$H_PCT")${H_PCT}%${RST}"
  (( SHOW_DUR )) && [[ -n "$H_DUR" ]] && h_seg+=" ${GRAY}${H_DUR}${RST}"
  add_seg "$h_seg"
fi

if [[ -n "$W_PCT" ]]; then
  w_seg="${DIM}wk${RST} $(color_for "$W_PCT")${W_PCT}%${RST}"
  (( SHOW_DUR )) && [[ -n "$W_DUR" ]] && w_seg+=" ${GRAY}${W_DUR}${RST}"
  add_seg "$w_seg"
fi

if [[ -z "$H_PCT" && -z "$W_PCT" ]]; then
  add_seg "${GRAY}quota --${RST}"
fi

if (( SHOW_MODEL )); then
  add_seg "${CYAN}${MODEL}${RST}"
fi

printf '%s\n' "$out"
