set -x
python3 -m http.server 8099 --directory film > /dev/null 2>&1 &
adb install -r phone.apk; adb logcat -c
adb shell am start -n $(adb shell pm list packages | grep -i absolute | sed 's/package://' | tr -d '\r')/.MainActivity || adb shell monkey -p $(adb shell pm list packages | grep -i absolute | sed 's/package://' | tr -d '\r') 1
for i in $(seq 60); do adb logcat -d | grep -q 'HEAR END' && break; sleep 3; done
adb logcat -d | grep -E 'HEAR|media_kit|mpv' | sed 's/.*HEAR //' > hear.txt; wc -l hear.txt; tail -c 60000 hear.txt
