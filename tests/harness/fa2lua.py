"""Rewrite FAF-dialect Lua into stock Lua 5.1, keeping every line where it was.

  a != b                  ->  a ~= b
  for k, v in t do        ->  for k, v in __ITER(t) do        (__ITER: tables iterate like FA)
  continue                ->  do break end, with the loop body wrapped in repeat ... until true
"""
import re, sys

KEYWORDS = set('and break do else elseif end false for function if in local nil not or repeat return then true until while continue'.split())

class LexError(Exception):
    pass

def lex(src):
    i, n = 0, len(src)
    toks = []
    while i < n:
        c = src[i]
        if c in ' \t\r\n\f\v':
            i += 1; continue
        if src.startswith('--', i):
            m = re.match(r'--\[(=*)\[', src[i:])
            if m:
                close = ']' + m.group(1) + ']'
                j = src.find(close, i + m.end())
                if j < 0: raise LexError('unfinished long comment at %d' % i)
                i = j + len(close)
            else:
                j = src.find('\n', i)
                i = n if j < 0 else j
            continue
        m = re.match(r'\[(=*)\[', src[i:])
        if m:
            close = ']' + m.group(1) + ']'
            j = src.find(close, i + m.end())
            if j < 0: raise LexError('unfinished long string at %d' % i)
            toks.append(('str', i, j + len(close))); i = j + len(close); continue
        if c in '"\'':
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == '\\': j += 2
                elif src[j] == '\n': raise LexError('unfinished string at %d' % i)
                else: j += 1
            toks.append(('str', i, j + 1)); i = j + 1; continue
        m = re.match(r'0[xX][0-9a-fA-F]+|(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?', src[i:])
        if m and (c.isdigit() or (c == '.' and i + 1 < n and src[i+1].isdigit())):
            toks.append(('num', i, i + m.end())); i += m.end(); continue
        m = re.match(r'[A-Za-z_][A-Za-z0-9_]*', src[i:])
        if m:
            w = m.group(0)
            toks.append(('kw' if w in KEYWORDS else 'name', i, i + m.end())); i += m.end(); continue
        for sym in ('...', '..', '==', '~=', '!=', '<=', '>=', '::'):
            if src.startswith(sym, i):
                toks.append(('sym', i, i + len(sym))); i += len(sym); break
        else:
            toks.append(('sym', i, i + 1)); i += 1
    return toks

def convert(src, name='?'):
    toks = lex(src)
    text = lambda t: src[t[1]:t[2]]
    edits = []   # (pos, remove_len, insert_text)
    stack = []
    counter = [0]
    LOOPS = ('for', 'while', 'repeat')
    for idx, t in enumerate(toks):
        kind, a, b = t
        w = text(t)
        prev = text(toks[idx-1]) if idx > 0 else ''
        if kind == 'sym' and w == '!=':
            edits.append((a, 2, '~='))
            continue
        if kind == 'sym' and w == '&' and idx + 1 < len(toks) and toks[idx+1][0] == 'num':
            edits.append((a, toks[idx+1][2] - a, ''))      # {&1 &8}: FA table preallocation
            continue
        if kind != 'kw':
            continue
        if prev in ('.', ':'):
            continue           # a field called like a keyword
        if w == 'function':
            stack.append({'k': 'function'})
        elif w == 'if':
            stack.append({'k': 'if'})
        elif w == 'for':
            stack.append({'k': 'for', 'do': None, 'in': None})
        elif w == 'while':
            stack.append({'k': 'while', 'do': None})
        elif w == 'in':
            top = stack[-1] if stack else None
            if top and top['k'] == 'for' and top['do'] is None and top['in'] is None:
                top['in'] = b
        elif w == 'do':
            top = stack[-1] if stack else None
            if top and top['k'] in ('for', 'while') and top['do'] is None:
                top['do'] = b
                if top['k'] == 'for' and top['in'] is not None:
                    edits.append((top['in'], 0, ' __ITER('))
                    edits.append((a, 0, ') '))
            else:
                stack.append({'k': 'do'})
        elif w == 'repeat':
            stack.append({'k': 'repeat', 'do': b})
        elif w == 'until':
            top = stack.pop()
            if top['k'] != 'repeat': raise LexError('%s: until without repeat at %d' % (name, a))
            if top.get('wrap'): raise LexError('%s: continue in repeat loop at %d' % (name, a))
        elif w == 'end':
            if not stack: raise LexError('%s: unbalanced end at %d' % (name, a))
            top = stack.pop()
            if top.get('wrap'):
                if top.get('brk'):
                    counter[0] += 1
                    flag = '__brk%d' % counter[0]
                    edits.append((top['do'], 0, ' local %s = false repeat ' % flag))
                    for (ba, bb) in top['brk']:
                        edits.append((ba, bb - ba, 'do %s = true break end' % flag))
                    edits.append((a, 0, ' until true if %s then break end ' % flag))
                else:
                    edits.append((top['do'], 0, ' repeat '))
                    edits.append((a, 0, ' until true '))
        elif w in ('continue', 'break'):
            for e in reversed(stack):
                if e['k'] == 'function':
                    raise LexError('%s: %s outside a loop at %d' % (name, w, a))
                if e['k'] in LOOPS:
                    if w == 'continue':
                        e['wrap'] = True
                        edits.append((a, b - a, 'do break end'))
                    else:
                        e.setdefault('brk', []).append((a, b))
                    break
            else:
                raise LexError('%s: %s outside a loop at %d' % (name, w, a))
    if stack: raise LexError('%s: unclosed block %s' % (name, stack[-1]['k']))
    out, last = [], 0
    for pos, rem, ins in sorted(edits, key=lambda e: e[0]):
        out.append(src[last:pos]); out.append(ins); last = pos + rem
    out.append(src[last:])
    return ''.join(out)

if __name__ == '__main__':
    src = open(sys.argv[1], encoding='latin-1').read()
    sys.stdout.write(convert(src, sys.argv[1]))
