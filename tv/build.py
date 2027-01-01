#!/usr/bin/env python3
"""Puts the television app together: python3 build.py <folder> [--test]. TMDB_KEY comes from the environment."""
import glob, json, os, re, shutil, sys
here = os.path.dirname(os.path.abspath(__file__)); out = sys.argv[1]; test = '--test' in sys.argv
read = lambda p: open(os.path.join(here, p), encoding='utf-8').read()
version = read('version.txt').strip(); key = 'a' * 32 if test else re.sub(r'\s', '', os.environ.get('TMDB_KEY', ''))
assert re.fullmatch(r'\d+\.\d+\.\d+', version) and re.fullmatch(r'[\w.\-]*', key)
os.makedirs(out, exist_ok=True)
style = read('src/app.css')
head = f"const AC_VERSION={json.dumps(version)},AC_TMDB={json.dumps(key)};"
# The look travels with the code, so an update can change both.
code = "(()=>{'use strict';\n" + head + "\ndocument.querySelector('style').textContent=" + json.dumps(style, ensure_ascii=False) + ";\n" + \
    '\n'.join(read(os.path.relpath(p, here)) for p in sorted(glob.glob(os.path.join(here, 'src/*.js')))) + \
    ("\nObject.assign(window,{SourcePage,App,Pages,Marks,Library,Source,Cloud,Engine,Tuner,Work,Info,Tmdb,small,Db,Imdb,Trend,openTitle2:()=>openTitle(Library.byKey('series/الجنوب سوق/2024'))});" if test else '') + "\nwindow.AC_SHA=sha256;App.start();})();\n"
w = lambda n, t: open(os.path.join(out, n), 'w', encoding='utf-8').write(t)
w('app.js', code)
w('shipped.js', f"window.AC_SHIPPED={json.dumps(version)};\n")
w('boot.js', read('boot.js'))
w('index.html', read('index.html').replace('@STYLE@', style).replace('<object id="plane" type="application/avplayer"></object>', '<div id="plane"></div>' if test else '<object id="plane" type="application/avplayer"></object>'))
w('config.xml', read('config.xml').replace('@VERSION@', version))
for f in ('Alexandria.ttf', 'icon.png'): shutil.copy(os.path.join(here, f), out)
