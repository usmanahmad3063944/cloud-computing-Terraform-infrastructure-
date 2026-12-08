#!/bin/bash
# Instructor tool: format the chapters' code, then rebuild labs/todo-app from chapters 14..N.
# Keeps .terraform folders, lock files and bootstrap's local state. Usage: rebuild.sh <last chapter number>
set -e
cd "$(dirname "$0")/../.."
D=docs/student-guide/deploy-the-app
chapters=$(ls $D/[0-9][0-9]-*.md | awk -F/ -v n="$1" '{split($NF,a,"-"); if (a[1]+0 <= n+0) print}')
python -I evidence/part2-guide/fmt_blocks.py $chapters
find labs/todo-app -path '*/.terraform' -prune -o \( -name '*.tf' -o -name '*.tfvars' \) -type f -print | xargs -r rm
python -I evidence/part2-guide/extract_code.py labs/todo-app $chapters > /dev/null
cd labs/todo-app && terraform fmt -check -recursive . && echo "rebuilt up to chapter $1, fmt OK"
