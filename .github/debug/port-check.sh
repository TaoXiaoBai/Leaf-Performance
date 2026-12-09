#!/usr/bin/env bash
# Temporary helper: find which fork patches need rework on this base and regenerate them.
set -u
features=leaf-server/minecraft-patches/features
mkdir -p /tmp/fork
mapfile -t fork < <(git diff --name-only --diff-filter=A refs/remotes/origin/ver/26.3 HEAD -- "$features" | sort)
echo "Fork patches: ${#fork[@]}"
for f in "${fork[@]}"; do mv "$f" /tmp/fork/; done

./gradlew applyAllPatches --stacktrace --no-daemon || { echo "UPSTREAM-APPLY-FAILED"; exit 1; }

src=leaf-server/src/minecraft/java
[ -d "$src/.git" ] || src=$(dirname "$(find leaf-server/src/minecraft -maxdepth 3 -name .git | head -1)")
echo "Source repo: $src"
cd "$src"
summary=()
for f in "${fork[@]}"; do
  p=/tmp/fork/$(basename "$f")
  name=$(basename "$f")
  if git am --3way -q "$p" >/dev/null 2>&1; then summary+=("OK   $name"); continue; fi
  git am --abort >/dev/null 2>&1
  git mailinfo /tmp/msg /tmp/body < "$p" > /tmp/info
  an=$(sed -n 's/^Author: //p' /tmp/info); ae=$(sed -n 's/^Email: //p' /tmp/info)
  ad=$(sed -n 's/^Date: //p' /tmp/info); subj=$(sed -n 's/^Subject: //p' /tmp/info)
  if git apply -C1 --check /tmp/body >/dev/null 2>&1; then
    git apply -C1 /tmp/body
    status=FUZZ
  else
    git apply -C1 --reject /tmp/body > /tmp/patchout 2>&1
    status=FAIL
    echo "=====FAIL-DETAIL $name"
    cat /tmp/patchout
    while IFS= read -r rej; do
      file=${rej%.rej}
      echo "-----REJ $rej"
      cat "$rej"
      first=$(grep -m1 '^-' "$rej" | grep -v '^---' | cut -c2- )
      if [ -n "$first" ] && [ -f "$file" ]; then
        echo "-----SEARCH first removed line in $file"
        grep -n -F -- "$(echo "$first" | sed 's/^ *//')" "$file" | head -5
      fi
      grep -o '^@@ -[0-9]*,[0-9]*' "$rej" | while read -r _ hdr; do
        n=${hdr#-}; n=${n%,*}; m=${hdr#*,}
        echo "-----CURRENT $file lines $((n>40 ? n-40 : 1))-$((n+m+40))"
        [ -f "$file" ] && sed -n "$((n>40 ? n-40 : 1)),$((n+m+40))p" "$file" | nl -ba -v $((n>40 ? n-40 : 1))
      done
      rm -f "$rej"
    done < <(find . -name '*.rej' -not -path './.git/*')
    echo "=====END-FAIL-DETAIL $name"
  fi
  find . -name '*.orig' -not -path './.git/*' -delete
  git add -A
  { echo "$subj"; echo; cat /tmp/msg; } > /tmp/commitmsg
  GIT_AUTHOR_NAME="$an" GIT_AUTHOR_EMAIL="$ae" GIT_AUTHOR_DATE="$ad" git commit -q --allow-empty -F /tmp/commitmsg
  summary+=("$status $name")
done
cd - >/dev/null
echo "=====SUMMARY"; printf '%s\n' "${summary[@]}"; echo "=====END-SUMMARY"

./gradlew rebuildMinecraftFeaturePatches --stacktrace --no-daemon > /tmp/rebuild.log 2>&1 || { grep -v '^\s*at ' /tmp/rebuild.log | tail -80; echo "REBUILD-FAILED"; }
for f in "${fork[@]}"; do
  name=$(basename "$f")
  subj=$(sed -n 's/^Subject: \[PATCH\] //p' "/tmp/fork/$name" | head -1)
  new=$(grep -l -F -x "Subject: [PATCH] $subj" "$features"/*.patch | head -1)
  echo "=====BEGIN-PATCH $name <- ${new:-MISSING}"
  [ -n "$new" ] && base64 -w0 "$new" && echo
  echo "=====END-PATCH $name"
done

./gradlew leaf-server:compileJava --stacktrace --no-daemon > /tmp/compile.log 2>&1 && echo "COMPILE-OK" || { grep -E 'error:|\.java:[0-9]+' /tmp/compile.log | head -150; echo "COMPILE-FAILED"; }
