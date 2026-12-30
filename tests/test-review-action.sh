#!/bin/sh
# Tests tools/i18n/review-action.sh – what the workflow "translation-review"
# does with an issue that carries the review of a native speaker
# (docs/TRANSLATING.md, "Read a translation on the website"):
#
#   check <n>   say in a comment what the review would change
#   apply <n>   take it into po/<code>.po on a branch, run the checks of the
#               translations, open a pull request
#
# The script runs in a copy of this repository with a repository of its own
# as "origin". GitHub is a "gh" made here: it hands out the issue and records
# what would be commented, labelled and opened.
#
#   tests/test-review-action.sh        (needs git, python3, node)
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
# git as it is on a fresh machine, not as this user has set it up
GIT_CONFIG_GLOBAL=/dev/null; export GIT_CONFIG_GLOBAL
check() {	# check <name> <condition> [info]
	if eval "$2"; then pass=$((pass + 1)); echo "PASS  $1"
	else fail=$((fail + 1)); echo "FAIL  $1"; [ -n "${3:-}" ] && printf '        %s\n' "$3" | head -30; fi
	return 0
}

# --- the repository: what is committed plus what is new here, nothing built ---
mkdir -p "$T/repo" "$T/bin" "$T/gh"
(cd "$TOP" && git ls-files -co --exclude-standard -z | tar --null -T - -cf - 2>/dev/null) | tar -xf - -C "$T/repo"
git init -q --bare "$T/origin.git"
(
	cd "$T/repo" || exit 1
	git init -q -b main . && git add -A
	git -c user.name=test -c user.email=test@example.org commit -q -m 'the repository'
	git remote add origin "$T/origin.git" && git push -q origin main
) || { echo "cannot set up the copy of the repository"; exit 1; }

# --- GitHub ---
cat > "$T/bin/gh" <<'EOF'
#!/bin/sh
# the gh of the test: G is its folder
printf '%s\n' "$*" >> "$G/calls"
case "$1 $2" in
'api repos/'*)
	case "$2" in
	*/issues/*) cat "$G/issue-${2##*/}.json" 2>/dev/null || { echo 'Not Found' >&2; exit 1; } ;;
	*/collaborators/*/permission) u=${2%/permission}; cat "$G/perm-${u##*/}" 2>/dev/null || echo read ;;
	*) exit 1 ;;
	esac ;;
'issue comment')
	n=$(ls "$G" | grep -c '^comment-'); cp "$5" "$G/comment-$n.md" ;;
'issue edit') ;;
'pr list') cat "$G/pr-open" 2>/dev/null ;;
'pr create')
	while [ $# -gt 0 ]; do case "$1" in --body-file) cp "$2" "$G/pr-body.md" ;; --title) printf '%s\n' "$2" > "$G/pr-title" ;; --base) printf '%s\n' "$2" > "$G/pr-base" ;; --head) printf '%s\n' "$2" > "$G/pr-head" ;; esac; shift; done
	echo 41 > "$G/pr-open"; echo 'https://github.com/UniqueDroid/ShareOS/pull/41' ;;
*) exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh"
G="$T/gh"; export G
PATH="$T/bin:$PATH"; export PATH
GITHUB_REPOSITORY=UniqueDroid/ShareOS; export GITHUB_REPOSITORY
echo admin > "$G/perm-jan"

# issue <n> <kind>: an issue of the user "olga" – its text is written by anyone
issue() {
	python3 - "$TOP" "$T/repo" "$1" "$2" "$T" > "$G/issue-$1.json" <<'EOF'
import importlib.util, json, os, sys
top, repo, n, kind, t = sys.argv[1:6]
sys.path.insert(0, os.path.join(repo, 'tools', 'i18n'))
import po
spec = importlib.util.spec_from_file_location('rev', os.path.join(repo, 'tools', 'i18n', 'apply-review.py'))
rev = importlib.util.module_from_spec(spec); spec.loader.exec_module(rev)
E = {e.key: e for e in po.read(os.path.join(repo, 'po', 'ru.po'))[1] if e.msgid}
unread = [e for e in E.values() if 'fuzzy' in e.flags and e.msgctxt is None and len(e.msgid) > 12 and '{' not in e.msgid]
a, b = unread[0], unread[1]
ln = lambda what, e, new=None: f'{what} {rev.entry_id(e.msgctxt, e.msgid)} {rev.text_hash(e.msgstr)}' + (' ' + json.dumps(new, ensure_ascii=False) if new is not None else '')
hostile = f'Hello $(touch {t}/pwned-body) `touch {t}/pwned-tick` ; touch {t}/pwned-semi\n"; touch {t}/pwned-quote #\n@everyone\n'
if kind == 'review':
    body = hostile + '\n```\nShareOS translation review v1\nlang: ru\nreviewer: Olga\n' + ln('ok', a) + '\n' + ln('fix', b, 'Исправленный перевод') + '\n```\n'
elif kind == 'newlang':
    # a language that is not there yet: its name, and two texts of the template translated
    T = [e for e in po.read(os.path.join(repo, 'po', 'shareos.pot'))[1] if e.msgid and e.msgctxt is None and '{' not in e.msgid][:2]
    body = hostile + '\n```\nShareOS translation review v1\nlang: nl\nname: Nederlands\nreviewer: Sanne\n' + ''.join(
        f'fix {rev.entry_id(e.msgctxt, e.msgid)} {rev.text_hash("")} ' + json.dumps('NL ' + e.msgid) + '\n' for e in T) + '```\n'
elif kind == 'stale':
    body = 'ShareOS translation review v1\nlang: ru\nok ' + rev.entry_id(a.msgctxt, a.msgid) + ' 00000000\n'
else:
    body = hostile + 'The Russian translation is fine.\n'
json.dump({'number': int(n), 'title': f'Translation review: Русский (ru) "; touch {t}/pwned-title #', 'body': body, 'user': {'login': 'olga'}}, sys.stdout)
open(os.path.join(t, 'ids'), 'w').write(json.dumps({'a': a.msgid, 'b': b.msgid}))
EOF
}
comments() { cat "$G"/comment-*.md 2>/dev/null; }
reset_gh() { rm -f "$G"/comment-*.md "$G/calls" "$G"/pr-*; }
branches() { git --git-dir="$T/origin.git" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '; }
ACT="$T/repo/tools/i18n/review-action.sh"
# read.py <ids>: the ru.po on standard input has the correction, and both texts are read
cat > "$T/read.py" <<EOF
import json, sys
sys.path.insert(0, '$T/repo/tools/i18n')
import po
open('$T/branch.po', 'w', encoding='utf-8').write(sys.stdin.read())
ids = json.load(open(sys.argv[1]))
E = {e.msgid: e for e in po.read('$T/branch.po')[1] if e.msgctxt is None}
a, b = E[ids['a']], E[ids['b']]
ok = b.msgstr == 'Исправленный перевод' and 'fuzzy' not in a.flags and 'fuzzy' not in b.flags and any('@olga' in c and 'issue #7' in c for c in a.tcomments)
sys.exit(0 if ok else 1)
EOF

# --- a new issue with a review: a comment, nothing else ---
issue 7 review
out=$(cd "$T/repo" && sh "$ACT" check 7 2>&1); rc=$?
check "check: says in one comment what the review would change" "[ $rc = 0 ] && [ \"\$(ls $G | grep -c '^comment-')\" = 1 ] && comments | grep -q '1 confirmed, 1 corrected'" "$out $(comments)"
check "check: … and how a maintainer takes it in (the label apply-review)" "comments | grep -q 'apply-review'" "$(comments)"
check "check: nothing is changed, pushed or opened" "[ -z \"\$(cd $T/repo && git status --porcelain)\" ] && [ \"\$(branches)\" = 'main ' ] && ! grep -q 'pr create' $G/calls" "$(cd "$T/repo" && git status --porcelain) / $(branches)"
reset_gh
issue 8 none
out=$(cd "$T/repo" && sh "$ACT" check 8 2>&1); rc=$?
check "check: an issue without a review gets the reason, no error" "[ $rc = 0 ] && comments | grep -q 'no review found'" "$out $(comments)"
reset_gh
out=$(cd "$T/repo" && sh "$ACT" check '7; touch '"$T"'/pwned-arg' 2>&1); rc=$?
check "what is not the number of an issue is refused" "[ $rc = 2 ] && [ ! -e $G/calls ]" "$out"

# --- the label: only a maintainer starts it ---
out=$(cd "$T/repo" && REVIEW_SENDER=mallory sh "$ACT" apply 7 2>&1); rc=$?
check "apply: the label of someone who may not write to the repository does nothing" "[ $rc = 0 ] && [ \"\$(branches)\" = 'main ' ] && ! grep -q 'pr create' $G/calls && comments | grep -qi 'maintainer'" "$out $(comments)"
check "apply: … and the label is taken off again" "grep -q 'issue edit 7 --remove-label apply-review' $G/calls" "$(cat "$G/calls")"
reset_gh

# --- the label of a maintainer: branch, checks, pull request ---
out=$(cd "$T/repo" && REVIEW_SENDER=jan sh "$ACT" apply 7 2>&1); rc=$?
check "apply: the review is on the branch review/issue-7" "[ $rc = 0 ] && [ \"\$(branches)\" = 'main review/issue-7 ' ]" "$out"
files=$(git --git-dir="$T/origin.git" diff --name-only main review/issue-7 | tr '\n' ' ')
check "apply: the commit changes po/ru.po and nothing else" "[ \"$files\" = 'po/ru.po ' ]" "$files"
check "apply: the correction is in the file, the two texts are read" "git --git-dir=$T/origin.git show review/issue-7:po/ru.po | python3 $T/read.py $T/ids" "$(git --git-dir="$T/origin.git" diff main review/issue-7 | head -40)"
who=$(git --git-dir="$T/origin.git" log -1 --format='%an <%ae>' review/issue-7)
check "apply: the commit is the action's, not a person's" "[ \"$who\" = 'github-actions[bot] <41898282+github-actions[bot]@users.noreply.github.com>' ]" "$who"
check "apply: a pull request from that branch to main" "[ \"\$(cat $G/pr-base 2>/dev/null)\" = main ] && [ \"\$(cat $G/pr-head 2>/dev/null)\" = review/issue-7 ]" "$(cat "$G/calls")"
check "apply: … that closes the issue and says what the checks said" "grep -q 'Closes #7' $G/pr-body.md && grep -q '1 confirmed, 1 corrected' $G/pr-body.md && grep -qi 'checks of the translations: passed' $G/pr-body.md" "$(cat "$G/pr-body.md" 2>/dev/null)"
check "apply: the title of the pull request is made here, the one of the issue is not used" "[ \"\$(cat $G/pr-title)\" = 'Translation review: ru (issue #7)' ]" "$(cat "$G/pr-title" 2>/dev/null)"
check "apply: the issue and the pull request say what the label does when it is set again (the branch is made anew)" "comments | grep -q 'made anew' && comments | grep -q 'by hand are lost' && grep -q 'by hand are lost' $G/pr-body.md" "$(comments)"
check "apply: the issue learns of the pull request, the label is taken off" "comments | grep -q 'pull/41' && grep -q 'issue edit 7 --remove-label apply-review' $G/calls" "$(comments)"
check "nothing of the text or the title of the issue was run as a command" "! ls $T | grep -q '^pwned'" "$(ls "$T")"
check "the working copy is back on main and clean" "[ \"\$(cd $T/repo && git symbolic-ref --short HEAD)\" = main ] && [ -z \"\$(cd $T/repo && git status --porcelain)\" ]" "$(cd "$T/repo" && git status --porcelain | head -5)"

# --- the label again: the same pull request, no second one ---
rm -f "$G"/comment-*.md "$G/calls"
out=$(cd "$T/repo" && REVIEW_SENDER=jan sh "$ACT" apply 7 2>&1); rc=$?
check "apply again: the branch is made anew from main, no second pull request" "[ $rc = 0 ] && ! grep -q 'pr create' $G/calls && [ \"\$(git --git-dir=$T/origin.git rev-list --count main..review/issue-7)\" = 1 ]" "$out $(cat "$G/calls")"
check "apply again: the issue says that the branch was made anew, and what that means for commits on it" "comments | grep -q 'was made anew' && comments | grep -q 'by hand are lost'" "$(comments)"
reset_gh

# --- a language that is not there yet: a file of its own, a pull request of its own ---
issue 12 newlang
out=$(cd "$T/repo" && sh "$ACT" check 12 2>&1); rc=$?
check "new language, check: the comment says that it is a new language, nothing is written" "[ $rc = 0 ] && comments | grep -q 'new language “Nederlands”' && comments | grep -q '2 translated' && [ -z \"\$(cd $T/repo && git status --porcelain)\" ]" "$out $(comments)"
reset_gh
out=$(cd "$T/repo" && REVIEW_SENDER=jan sh "$ACT" apply 12 2>&1); rc=$?
files=$(git --git-dir="$T/origin.git" diff --name-only main review/issue-12 2>/dev/null | tr '\n' ' ')
check "new language, apply: the branch holds po/draft/nl.po and nothing else" "[ $rc = 0 ] && [ \"$files\" = 'po/draft/nl.po ' ]" "$out / $files"
check "new language, apply: the two translations are in it" "[ \"\$(git --git-dir=$T/origin.git show review/issue-12:po/draft/nl.po | grep -c '^msgstr \\\"NL ')\" = 2 ]" "$(git --git-dir="$T/origin.git" show review/issue-12:po/draft/nl.po 2>&1 | head -20)"
check "new language, apply: the pull request says what it is" "[ \"\$(cat $G/pr-title 2>/dev/null)\" = 'New language in the making: nl (issue #12)' ] && grep -q 'Closes #12' $G/pr-body.md && grep -q 'does not build it' $G/pr-body.md" "$(cat "$G/pr-title" 2>/dev/null) $(cat "$G/pr-body.md" 2>/dev/null | head -5)"
check "new language: the working copy is back on main and clean, nothing was run" "[ \"\$(cd $T/repo && git symbolic-ref --short HEAD)\" = main ] && [ -z \"\$(cd $T/repo && git status --porcelain)\" ] && ! ls $T | grep -q '^pwned'" "$(cd "$T/repo" && git status --porcelain | head -5)"
reset_gh
# --- a review of which nothing can be taken ---
issue 9 stale
out=$(cd "$T/repo" && REVIEW_SENDER=jan sh "$ACT" apply 9 2>&1); rc=$?
check "apply: nothing to take over – a comment with the reason, no branch, no pull request" "[ $rc = 0 ] && ! branches | grep -q 'issue-9' && ! grep -q 'pr create' $G/calls && comments | grep -q 'changed since it was read' && grep -q 'remove-label' $G/calls" "$out $(comments)"
reset_gh

# --- the checks of the translations fail: no pull request ---
(
	cd "$T/repo" || exit 1
	python3 - <<'EOF'
import sys
sys.path.insert(0, 'tools/i18n')
import po
head, es = po.read('po/de.po')
e = next(e for e in es if e.msgid == 'Log out')
e.msgstr = ''          # the German of a text is missing: the checks of main fail
po.write('po/de.po', head, es, comment=po.leading_comment('po/de.po'))
EOF
	git -c user.name=test -c user.email=test@example.org commit -q -am 'a German text is missing' && git push -q origin main
)
issue 10 review
out=$(cd "$T/repo" && REVIEW_SENDER=jan sh "$ACT" apply 10 2>&1); rc=$?
check "apply: the checks fail – no branch, no pull request, the issue says so (exit 1)" "[ $rc = 1 ] && ! branches | grep -q 'issue-10' && ! grep -q 'pr create' $G/calls && comments | grep -qi 'checks of the translations failed' && grep -q 'remove-label' $G/calls" "$out $(comments)"
check "apply: … and the working copy is clean again" "[ \"\$(cd $T/repo && git symbolic-ref --short HEAD)\" = main ] && [ -z \"\$(cd $T/repo && git status --porcelain)\" ]" "$(cd "$T/repo" && git status --porcelain | head -5)"

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
