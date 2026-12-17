#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
META_ADS_SH="$SCRIPT_DIR/meta-ads.sh"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

make_stub_social() {
  local mode="$1"
  local bin_dir="$TMP_DIR/bin-$mode"
  mkdir -p "$bin_dir"
  cat >"$bin_dir/social" <<EOF
#!/usr/bin/env bash
set -euo pipefail
mode="$mode"
args="\$*"
if [[ "\$args" == *"marketing status"* ]]; then
  cat <<'OUT'
Marketing Status:
  Ad Account: act_10152777929561116
  Name: Shape
  Currency: USD
  Timezone: America/Los_Angeles
  Spend today: 350.05
  Impressions today: 4468
  Clicks today: 237
  Active campaigns: 13
OUT
  exit 0
fi
if [[ "\$args" == *"marketing campaigns"* ]]; then
  echo "┌──────────────┬─────┬────────┐"
  echo "│ name         │ id  │ status │"
  for i in \$(seq 1 13); do
    echo "├──────────────┼─────┼────────┤"
    echo "│ Campaign_\$i  │ \$i  │ ACTIVE │"
  done
  echo "└──────────────┴─────┴────────┘"
  exit 0
fi
if [[ "\$args" == *"marketing insights"* ]]; then
  if [[ "\$mode" == "empty" ]]; then
    echo "[]"
    exit 0
  fi
  if [[ "\$mode" == "api_error" ]]; then
    echo '{"error":{"message":"Application request limit reached"}}'
    exit 0
  fi
  if [[ "\$args" == *"--level campaign"* ]]; then
    if [[ "\$args" == *"--json"* ]]; then
      echo "- Submitting async insights job..."
      cat <<'JSON'
[
  {"date_start":"2026-12-10","date_stop":"2026-12-16","campaign_name":"Cold Demo","spend":"2767.69","impressions":"20194","clicks":"491","ctr":"2.43","cpc":"5.64"},
  {"date_start":"2026-12-10","date_stop":"2026-12-16","campaign_name":"Purchase Retargeting","spend":"900.10","impressions":"10000","clicks":"200","ctr":"2.00","cpc":"4.50"}
]
JSON
    else
      echo "┌────────────┬────────────┬─────────┬─────────────┬────────┐"
      echo "│ date_start │ date_stop  │ spend   │ impressions │ clicks │"
      echo "├────────────┼────────────┼─────────┼─────────────┼────────┤"
      echo "│ 2026-12-10 │ 2026-12-16 │ 2767.69 │ 20194       │ 491    │"
      echo "└────────────┴────────────┴─────────┴─────────────┴────────┘"
    fi
    exit 0
  fi
  if [[ "\$args" == *"--time-increment 1"* ]]; then
    if [[ "\$args" == *"--json"* ]]; then
      echo "- Submitting async insights job..."
      cat <<'JSON'
[
  {"date_start":"2026-12-15","date_stop":"2026-12-15","ad_name":"Ad Alpha","impressions":"1744","ctr":"2.10","cpc":"4.12","frequency":"3.45"},
  {"date_start":"2026-12-16","date_stop":"2026-12-16","ad_name":"Ad Beta","impressions":"986","ctr":"1.85","cpc":"5.01","frequency":"2.10"}
]
JSON
    else
      echo "┌────────────┬────────────┬─────────────┐"
      echo "│ date_start │ date_stop  │ impressions │"
      echo "├────────────┼────────────┼─────────────┤"
      echo "│ 2026-12-15 │ 2026-12-15 │ 1744        │"
      echo "└────────────┴────────────┴─────────────┘"
    fi
    exit 0
  fi
  if [[ "\$args" == *"--level ad"* && "\$args" == *"--json"* ]]; then
    echo "- Submitting async insights job..."
    cat <<'JSON'
[
  {"ad_name":"Smaller Spend Ad","spend":"99.00","impressions":"1000","clicks":"20","cpc":"4.95","ctr":"2.00"},
  {"ad_name":"Top Spend Ad","spend":"1200.50","impressions":"12000","clicks":"300","cpc":"4.00","ctr":"2.50"}
]
JSON
    exit 0
  fi
fi
exit 1
EOF
  chmod +x "$bin_dir/social"
  printf '%s\n' "$bin_dir"
}

# 1. Normal happy path with Meta string-typed numbers & 13 active campaigns
BIN_OK="$(make_stub_social ok)"
OUT_OK="$(PATH="$BIN_OK:$PATH" bash "$META_ADS_SH" daily-check)"

grep -q "Campaign_13" <<<"$OUT_OK" || fail "Q2 truncated active campaigns before Campaign_13"
grep -q "campaign_name" <<<"$OUT_OK" || fail "Q3 missing campaign_name column"
grep -q "Cold Demo" <<<"$OUT_OK" || fail "Q3 missing campaign name row"
! grep -q "Parsing insights..." <<<"$OUT_OK" || fail "Q4 hit jq string-negation parse failure"
grep -q "• Top Spend Ad — \$1200.50 spend, 2.50% CTR, \$4.00 CPC" <<<"$OUT_OK" || fail "Q4 missing formatted top ad bullet"
# Verify numerical sort (1200.50 comes before 99.00, not lexicographic '9' > '1')
TOP_LINE="$(grep -n "Top Spend Ad" <<<"$OUT_OK" | head -n1 | cut -d: -f1)"
SMALL_LINE="$(grep -n "Smaller Spend Ad" <<<"$OUT_OK" | head -n1 | cut -d: -f1)"
[[ "$TOP_LINE" -lt "$SMALL_LINE" ]] || fail "Q4 did not sort spend numerically descending"
for col in ad_name date_start impressions ctr cpc frequency; do
  grep -q "$col" <<<"$OUT_OK" || fail "Q5 missing fatigue column: $col"
done
grep -q "Ad Alpha" <<<"$OUT_OK" || fail "Q5 missing Ad Alpha row"
! grep -q "No daily breakdown available" <<<"$OUT_OK" || fail "Q5 printed contradictory no-data label alongside rows"
echo "PASS: daily-check renders all campaigns, campaign_name, numeric top ads, and full fatigue columns"

# 2. Negative semantics: empty array must report no data cleanly without fabricating rows
BIN_EMPTY="$(make_stub_social empty)"
OUT_EMPTY="$(PATH="$BIN_EMPTY:$PATH" bash "$META_ADS_SH" daily-check)"
grep -q "No ad-level data available" <<<"$OUT_EMPTY" || fail "empty Q4 did not report no ad-level data"
grep -q "No daily breakdown available" <<<"$OUT_EMPTY" || fail "empty Q5 did not report no daily breakdown"
echo "PASS: empty insights report clean no-data labels"

# 3. Negative semantics: API error object must surface error rather than claiming no data or parse crash
BIN_ERR="$(make_stub_social api_error)"
OUT_ERR="$(PATH="$BIN_ERR:$PATH" bash "$META_ADS_SH" daily-check)"
grep -q "Application request limit reached" <<<"$OUT_ERR" || fail "API error message not surfaced in daily-check"
! grep -q "Parsing insights..." <<<"$OUT_ERR" || fail "API error caused Parsing insights fallback"
echo "PASS: API error object surfaced cleanly"

echo "PASS"
