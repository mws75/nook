#!/bin/zsh
# runs each mode, tries to capture the window when the app prints CAPTURE <id>
cd "${0:a:h}"; mode=$1; extra=${2:-0}; L=out/log-$mode-$extra.txt; : > $L
out/FloorSpike.app/Contents/MacOS/FloorSpike --mode $mode --extra $extra --out $PWD/out > $L 2>out/err-$mode.txt & pid=$!
for i in {1..80}; do id=$(grep -o 'CAPTURE [0-9]*' $L | awk '{print $2}'); [[ -n $id ]] && break; kill -0 $pid 2>/dev/null || break; sleep 0.25; done
[[ -n $id ]] && screencapture -x -o -l$id out/win-$mode.png; 
for i in {1..80}; do kill -0 $pid 2>/dev/null || break; sleep 0.5; done; kill $pid 2>/dev/null; wait $pid; echo "exit $?"; cat $L; head -c 600 out/err-$mode.txt
