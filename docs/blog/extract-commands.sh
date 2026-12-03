#!/bin/sh
# Print every ```bash block from the blog series (parts 1-5, in order) as one script, so the
# copy-and-paste sections can be tested exactly as a reader would run them. Blocks fenced as
# ```shell are host commands or alternatives and are left out. Usage, from the repo root:
#   sh docs/blog/extract-commands.sh > /tmp/blog-commands.sh
#   docker run --rm -v /tmp/blog-commands.sh:/blog-commands.sh:ro nhc98-on-hugs bash /blog-commands.sh
# The script ends with the repository's own checks (verify.sh), which print PASS or FAIL.
cd "$(dirname "$0")"
for part in bootstrapping-haskell-1-nhc98 bootstrapping-haskell-2-ghc-302 \
            bootstrapping-haskell-3-the-where-bug bootstrapping-haskell-4-ghc-402 \
            bootstrapping-haskell-5-ghc-622; do
  awk -v part="$part" '
    /^```bash$/ { n++; printf "echo \"=== %s block %d: $(date)\"\n", part, n; inblock = 1; next }
    /^```/      { if (inblock) { inblock = 0; print "" } next }
    inblock     { print }
  ' "$part/index.md"
done
cat <<'EOF'
echo "=== verify: $(date)"
bash /usr/src/verify.sh nhc98
bash /usr/src/verify.sh ghc302
bash /usr/src/verify.sh ghc402
for p in ghc408 happy113 ghc504 happy114 ghc622; do bash /usr/src/verify.sh $p; done
EOF
