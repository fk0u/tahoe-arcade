#!/usr/bin/env python3
"""GDScript 3 runs `b` unconditionally in `if x: a; b` (only `a` belongs to the if). This rewrites such one-line
headers (if/elif/else/for/while) into blocks. Usage: python3 tools/inlinefix.py scripts/**/*.gd"""
import re
import sys

PAT = re.compile(r'^(\t*)((?:if|elif|else|for|while)\b[^:\n]*:|else:)[ \t]+([^#\n]*;[^#\n]*)$', re.M)

for f in sys.argv[1:]:
    s = open(f).read()
    n = PAT.sub(lambda m: m.group(1) + m.group(2) + ''.join('\n' + m.group(1) + '\t' + x.strip()
                                                           for x in m.group(3).split(';') if x.strip()), s)
    if n != s:
        open(f, 'w').write(n)
        print("fixed", f)
