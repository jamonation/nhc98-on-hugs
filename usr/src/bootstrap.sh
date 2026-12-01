#!/bin/bash
# Resumable driver for the whole chain, run inside the Woody root as root.
# Usage: bash bootstrap.sh nhc98|ghc302|ghc402|all
#   nhc98   Hugs -> nhc98 (build.sh)       then verify.sh nhc98
#   ghc302  nhc98 -> GHC 3.02 (ghc302.sh)  then verify.sh ghc302
#   ghc402  GHC 3.02 -> GHC 4.02 (ghc402.sh) then verify.sh ghc402
# Each stage S of script X logs to /usr/src/logs/X.S.log, and on success touches
# /usr/src/stamps/X.S and appends "X S <seconds>" to /usr/src/logs/timings.
# A stamped stage is skipped, so after fixing a failure just run the same command again.
# (To redo a stage on purpose: delete its stamp, and see BOOTSTRAP.md for what else to delete.)
SRC=/usr/src
LOGS=$SRC/logs
STAMPS=$SRC/stamps
NHC98_STAGES="scrub hugs runtime wrappers patches preprocess script prelude hmake hmakerc compiler hsc2hs base libs link selfhost"
GHC302_STAGES="gcc27 unpack scrub tools parser glue cpphs hsc libs rts cstage install hello"
GHC402_STAGES="unpack scrub config happy compiler rts libs hello"
PART=${1:-}
case $PART in
  nhc98|ghc302|ghc402|all) ;;
  *) echo "usage: bash bootstrap.sh nhc98|ghc302|ghc402|all"; exit 2;;
esac
mkdir -p $LOGS $STAMPS
cd $SRC

check_inputs() {
  for f in ghc-3.02-src.tar.gz ghc-4.02-src.tar.gz happy-1.6.tar.gz gcc272.deb \
           hugs98-plus-Sep2006.tar.gz nhc98src-1.22.tar.gz; do
    [ -s $SRC/$f ] || { echo "missing input $SRC/$f (run fetch-sources.sh on the host, then mkroot.sh)"; exit 1; }
  done
  # MD5SUMS has no line for happy-1.6.tar.gz (it is built from a pinned git tree)
  if md5sum -c $SRC/MD5SUMS > $LOGS/md5check.log 2>&1; then echo "inputs: md5 ok"
  else cat $LOGS/md5check.log; echo "an input does not match MD5SUMS"; exit 1; fi
  mem=`grep '^MemTotal' /proc/meminfo | awk '{print $2}'`
  if [ -n "$mem" ] && [ "$mem" -lt 2097152 ]; then
    echo "WARNING: GHC 4.02's libraries need ~2 GB of RAM (this machine has $mem kB); the build may die with 'out of memory'"
  fi
}

run_stage() { # <script> <stage>
  x=$1; s=$2
  if [ -f $STAMPS/$x.$s ]; then echo "[$x $s] skip (stamped)"; return 0; fi
  echo "[$x $s] start `date`"
  t0=`date +%s`
  if bash $SRC/$x.sh $s > $LOGS/$x.$s.log 2>&1; then
    t1=`date +%s`
    touch $STAMPS/$x.$s
    echo "$x $s `expr $t1 - $t0`" >> $LOGS/timings
    echo "[$x $s] done in `expr $t1 - $t0`s"
    if [ "$x.$s" = "build.scrub" ]; then bash $SRC/verify.sh scrubbed || exit 1; fi
  else
    echo "[$x $s] FAILED. Last 20 lines of $LOGS/$x.$s.log:"
    tail -20 $LOGS/$x.$s.log
    echo "fix, then rerun: bash bootstrap.sh $PART"
    exit 1
  fi
}

run_part() { # <part> <script> <stages>
  p=$1; x=$2; stages=$3
  for s in $stages; do run_stage $x $s; done
  bash $SRC/verify.sh $p || { echo "fix, then rerun: bash bootstrap.sh $PART"; exit 1; }
}

check_inputs
case $PART in
  nhc98)  run_part nhc98 build "$NHC98_STAGES";;
  ghc302) run_part ghc302 ghc302 "$GHC302_STAGES";;
  ghc402) run_part ghc402 ghc402 "$GHC402_STAGES";;
  all)
    run_part nhc98 build "$NHC98_STAGES"
    run_part ghc302 ghc302 "$GHC302_STAGES"
    run_part ghc402 ghc402 "$GHC402_STAGES";;
esac
echo "timings (script stage seconds): $LOGS/timings"
