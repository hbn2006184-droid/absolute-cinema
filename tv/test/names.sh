#!/bin/bash
# Checks that the television gives every title the same key the computer does. Needs dart and node.
set -euo pipefail
cd "$(dirname "$0")/../.."
dart compile exe tv/test/names.dart -o /tmp/names-dart > /dev/null
/tmp/names-dart < "$1" > /tmp/names-dart.txt
node -e '
const fs=require("fs"),vm=require("vm"),c=vm.createContext({});
vm.runInContext(fs.readFileSync("tv/src/1-work.js","utf8")+";this.W=Work",c);
const want=fs.readFileSync("/tmp/names-dart.txt","utf8").split("\n");let bad=0;
fs.readFileSync(process.argv[1],"utf8").split("\n").slice(0,-1).forEach((s,i)=>{const [n,y]=c.W.cleanTitle(s);
 const got=JSON.stringify([c.W.qualityOf(s),c.W.displayName(s),c.W.normalize(s),n,y,c.W.titleKey("movie",n,y),c.W.loose(s)]);
 if(got!==JSON.stringify(JSON.parse(want[i]))&&bad++<5)console.log(s,got,want[i])});
if(bad){console.log("different:",bad);process.exit(1)}' "$1"
