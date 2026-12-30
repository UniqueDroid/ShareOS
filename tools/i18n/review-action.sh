#!/bin/sh
# What the workflow "translation-review" does with an issue that carries the
# review of a native speaker (docs/TRANSLATING.md, "Read a translation on the
# website"):
#
#   review-action.sh check <issue>   say in a comment what the review would change
#   review-action.sh apply <issue>   take it into po/<code>.po on the branch
#                                    review/issue-<n>, run the checks of the
#                                    translations and open a pull request
#
# "apply" is started by the label apply-review. REVIEW_SENDER is who set it:
# only someone who may write to the repository gets more than a comment.
#
# The text of an issue is written by anyone. Nothing of it is part of a
# command here: this script gets the number of the issue, apply-review.py
# fetches the text itself and reads it line by line, and what is said back
# is a block of text. Needs gh (GH_TOKEN, GITHUB_REPOSITORY), git, python3, node.
set -u
LABEL=apply-review
PAGE=https://uniquedroid.github.io/ShareOS/translate.html
BOT_NAME='github-actions[bot]'
BOT_MAIL='41898282+github-actions[bot]@users.noreply.github.com'

mode=${1:-}
issue=${2:-}
case "$mode" in check|apply) ;; *) echo "usage: review-action.sh check|apply <issue>" >&2; exit 2 ;; esac
case "$issue" in ''|*[!0-9]*) echo "review-action: not the number of an issue" >&2; exit 2 ;; esac
cd "$(dirname "$0")/../.." || exit 2

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
report=$tmp/report.md
note=$tmp/comment.md

comment() { gh issue comment "$issue" --body-file "$note" >/dev/null; }
unlabel() { gh issue edit "$issue" --remove-label "$LABEL" >/dev/null 2>&1; return 0; }
# the label is a "start over": said where a maintainer reads it
again() { echo "Setting the label \`$LABEL\` again starts over: the branch \`review/issue-$issue\` is made anew from \`${base:-main}\` and this review, and commits pushed onto it by hand are lost."; }
# what the tool said; without it (the tool broke) a line that says so
said() { if [ -s "$report" ]; then cat "$report"; else echo 'apply-review.py gave no answer.'; fi; }

# the checks a change of a translation has to pass (the same as in build.yml)
checks() {
	m=''
	command -v msgfmt >/dev/null 2>&1 && m=--msgfmt
	python3 tools/i18n/build-lang.py --all &&
		python3 tests/check-i18n.py &&
		node tests/check-i18n-coverage.js &&
		node tests/test-i18n-engine.js &&
		python3 tests/test-i18n-po.py $m &&
		python3 tests/test-i18n-build.py $m
}

if [ "$mode" = check ]; then
	python3 tools/i18n/apply-review.py --check --report "$report" --issue "$issue" >/dev/null
	rc=$?
	{
		echo '**What this review would change**'
		echo
		said
		echo
		if [ "$rc" -lt 2 ]; then
			echo "Thank you for reading. A maintainer takes it into the translation with the label \`$LABEL\`; a text counts as read once that pull request is merged."
		else
			echo "This issue carries no review that can be read. The page $PAGE writes one."
		fi
	} > "$note"
	comment
	exit 0
fi

# --- apply: only for someone who may write to the repository ---
sender=${REVIEW_SENDER:-}
perm=none
case "$sender" in
'' | *[!A-Za-z0-9-]*) ;;
*) perm=$(gh api "repos/${GITHUB_REPOSITORY:-UniqueDroid/ShareOS}/collaborators/$sender/permission" --jq .permission 2>/dev/null) ;;
esac
case "$perm" in
admin | maintain | write) ;;
*)
	echo "The label \`$LABEL\` takes a review into the translation. Only a maintainer of the repository can start that – nothing was done." > "$note"
	comment
	unlabel
	exit 0
	;;
esac

base=$(git symbolic-ref --short HEAD) || exit 2
branch=review/issue-$issue
# back to where the script started, whatever was changed meanwhile
back() {
	git checkout -q -f "$base" 2>/dev/null
	git branch -q -D "$branch" 2>/dev/null
	git clean -q -f -d po/draft 2>/dev/null   # the file of a new language that was not committed
	return 0
}

git checkout -q -B "$branch" || exit 2
python3 tools/i18n/apply-review.py --report "$report" --issue "$issue" >/dev/null
rc=$?
changed=$(git status --porcelain --untracked-files=all | cut -c4-)   # a new language is a new file
if [ "$rc" -ge 2 ] || [ -z "$changed" ]; then
	{
		echo '**Nothing was taken over**'
		echo
		said
	} > "$note"
	comment
	unlabel
	back
	exit 0
fi
# a review is of one language: one file, and no other – of a language of the
# box (po/), or of a language in the making (po/draft/), which nothing builds
draft=
case "$changed" in
po/[a-z][a-z].po | po/[a-z][a-z][a-z].po) ;;
po/draft/[a-z][a-z].po | po/draft/[a-z][a-z][a-z].po) draft=1 ;;
*)
	echo '**Not taken over:** the review changed more than the file of one language.' > "$note"
	comment
	unlabel
	back
	exit 1
	;;
esac
lang=${changed##*/}
lang=${lang%.po}
if [ -n "$draft" ]; then
	title="New language in the making: $lang (issue #$issue)"
	took="People translate ShareOS into a language it does not have yet on the [website]($PAGE); this is the part of issue #$issue. \`tools/i18n/review-action.sh\` took it into \`po/draft/$lang.po\`, a language in the making: the firmware does not build it, the website offers it for the next parts. A maintainer moves it to \`po/\` when it is complete (docs/TRANSLATING.md, *A new language*)."
else
	title="Translation review: $lang (issue #$issue)"
	took="A native speaker read these texts on the [website]($PAGE) and sent issue #$issue. \`tools/i18n/review-action.sh\` took the review into \`po/$lang.po\`: a confirmed text loses its \`fuzzy\`, a corrected one gets the new translation."
fi

if ! checks > "$tmp/checks.log" 2>&1; then
	{
		echo '**The checks of the translations failed** – no pull request was opened.'
		echo
		said
		echo
		echo 'The last lines of the checks:'
		echo
		echo '```text'
		tail -n 25 "$tmp/checks.log" | tr -d '`'
		echo '```'
		[ -n "${GITHUB_RUN_ID:-}" ] && echo && echo "Run: ${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/$GITHUB_RUN_ID"
	} > "$note"
	comment
	unlabel
	back
	exit 1
fi

summary=$(sed -n 2p "$report")
git add "$changed"
git -c user.name="$BOT_NAME" -c user.email="$BOT_MAIL" commit -q -m "$title" -m "$summary" || { back; exit 1; }
if ! git push -q --force origin "$branch" 2> "$tmp/push.log"; then
	{
		echo '**Not taken over:** the branch could not be pushed.'
		echo
		echo '```text'
		tr -d '`' < "$tmp/push.log" | tail -n 10
		echo '```'
	} > "$note"
	comment
	unlabel
	back
	exit 1
fi

pr=$(gh pr list --head "$branch" --state open --json number --jq '.[].number' 2>/dev/null | head -n 1)
if [ -z "$pr" ]; then
	{
		echo "Closes #$issue"
		echo
		echo "$took"
		echo
		said
		echo
		echo 'Checks of the translations: passed (`build-lang.py --all`, `check-i18n.py`, `check-i18n-coverage.js`, `test-i18n-engine.js`, `test-i18n-po.py`, `test-i18n-build.py`).'
		echo
		echo 'Before merging, look at the corrected texts under *Files changed*: the tool checks their form, not what they say. The other workflows do not run on a pull request an action opened; they run on `main` after the merge.'
		echo
		again
	} > "$tmp/pr.md"
	where=$(gh pr create --base "$base" --head "$branch" --title "$title" --body-file "$tmp/pr.md" 2> "$tmp/pr.log")
	if [ -z "$where" ]; then
		{
			echo "**The review is on the branch \`$branch\`, but the pull request could not be opened.**"
			echo
			echo '```text'
			tr -d '`' < "$tmp/pr.log" | tail -n 10
			echo '```'
			echo
			echo 'Settings → Actions → General → “Allow GitHub Actions to create and approve pull requests” must be on.'
		} > "$note"
		comment
		unlabel
		back
		exit 1
	fi
	how="Taken into a pull request: $where"
else
	how="Pull request #$pr was made anew from this review and the current \`$base\`."
fi
{
	echo "**$how**"
	echo
	said
	echo
	echo 'The texts count as read once the pull request is merged.'
	echo
	again
} > "$note"
comment
unlabel
back
exit 0
