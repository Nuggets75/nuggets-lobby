"""Build a lowercase-path mirror of a FA source tree with every .lua file converted (fa2lua)."""
import os, sys, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fa2lua import convert, LexError
src, dst = sys.argv[1], sys.argv[2]
subdirs = sys.argv[3:] or ['lua']
fails = 0
for sub in subdirs:
    for root, dirs, files in os.walk(os.path.join(src, sub)):
        for f in files:
            p = os.path.join(root, f)
            rel = os.path.relpath(p, src).lower()
            q = os.path.join(dst, rel)
            os.makedirs(os.path.dirname(q), exist_ok=True)
            if f.lower().endswith('.lua') or f.lower().endswith('.bp'):
                try:
                    data = convert(open(p, encoding='latin-1').read(), rel)
                except LexError as e:
                    fails += 1; print('LEX', e); data = open(p, encoding='latin-1').read()
                open(q, 'w', encoding='latin-1').write(data)
            else:
                shutil.copyfile(p, q)
print('fails', fails)
