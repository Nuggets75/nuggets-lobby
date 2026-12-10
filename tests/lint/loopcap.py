# Finds closures that capture a for-loop variable. In FA's Lua 5.0 every iteration shares one
# loop variable, so such a closure reads the last (or a nil) value when it runs later.
import re, sys
from luaparser import ast, astnodes as N

def rewrite(src):
    return re.sub(r'\bfor ([^=\n]+?) in ([A-Za-z_][A-Za-z0-9_.]*(\[[^\]]*\])?(\.[A-Za-z_]+)?) do',
                  r'for \1 in pairs(\2) do', src)

hits = []

def line(node):
    for attr in ('line', 'lineno'):
        v = getattr(node, attr, None)
        if v: return v
    t = getattr(node, 'first_token', None)
    if t is not None:
        try: return t.line
        except Exception: pass
    return '?'

def walk(node, env, fn_depth, fname):
    if node is None: return
    if isinstance(node, list):
        for n in node: walk(n, env, fn_depth, fname)
        return
    if isinstance(node, N.Block):
        local = dict(env)
        for st in node.body:
            stmt(st, local, fn_depth, fname)
        return
    expr(node, env, fn_depth, fname)

def declare(env, names):
    for n in names:
        if isinstance(n, N.Name): env[n.id] = ('other', 0)

def stmt(st, env, d, f):
    if isinstance(st, N.LocalAssign):
        for v in st.values or []: expr(v, env, d, f)
        declare(env, st.targets)
    elif isinstance(st, N.LocalFunction):
        env[st.name.id] = ('other', 0)
        func(st.args, st.body, env, d, f)
    elif isinstance(st, N.Fornum):
        expr(st.start, env, d, f); expr(st.stop, env, d, f); expr(st.step, env, d, f)
        inner = dict(env); inner[st.target.id] = ('loop', d)
        walk(st.body, inner, d, f)
    elif isinstance(st, N.Forin):
        for it in st.iter: expr(it, env, d, f)
        inner = dict(env)
        for t in st.targets: inner[t.id] = ('loop', d)
        walk(st.body, inner, d, f)
    elif isinstance(st, (N.Function, N.Method)):
        if isinstance(st, N.Function): expr(st.name, env, d, f)
        else: expr(st.source, env, d, f)
        func(st.args, st.body, env, d, f, is_method=isinstance(st, N.Method))
    elif isinstance(st, N.Block):
        walk(st, env, d, f)
    elif isinstance(st, N.If):
        expr(st.test, env, d, f); walk(st.body, env, d, f)
        if st.orelse is not None:
            if isinstance(st.orelse, N.Block): walk(st.orelse, env, d, f)
            else: stmt(st.orelse, env, d, f)
    elif isinstance(st, N.ElseIf):
        expr(st.test, env, d, f); walk(st.body, env, d, f)
        if st.orelse is not None:
            if isinstance(st.orelse, N.Block): walk(st.orelse, env, d, f)
            else: stmt(st.orelse, env, d, f)
    elif isinstance(st, N.While):
        expr(st.test, env, d, f); walk(st.body, env, d, f)
    elif isinstance(st, N.Repeat):
        walk(st.body, env, d, f); expr(st.test, env, d, f)
    elif isinstance(st, N.Do):
        walk(st.body, env, d, f)
    elif isinstance(st, N.Assign):
        for v in st.values: expr(v, env, d, f)
        for t in st.targets: expr(t, env, d, f)
    elif isinstance(st, N.Return):
        for v in (st.values or []): expr(v, env, d, f)
    else:
        expr(st, env, d, f)

def func(args, body, env, d, f, is_method=False):
    inner = dict(env)
    for a in args:
        if isinstance(a, N.Name): inner[a.id] = ('other', 0)
    inner['self'] = ('other', 0)
    walk(body, inner, d + 1, f)

def expr(e, env, d, f):
    if e is None: return
    if isinstance(e, list):
        for x in e: expr(x, env, d, f)
        return
    if isinstance(e, N.Name):
        kind = env.get(e.id)
        if kind and kind[0] == 'loop' and d > kind[1]:
            hits.append((f, line(e), e.id))
        return
    if isinstance(e, N.Index):
        expr(e.value, env, d, f)
        if getattr(e, 'notation', None) == N.IndexNotation.SQUARE: expr(e.idx, env, d, f)
        return
    if isinstance(e, N.Invoke):
        expr(e.source, env, d, f)
        for a in e.args: expr(a, env, d, f)
        return
    if isinstance(e, N.Call):
        expr(e.func, env, d, f)
        for a in e.args: expr(a, env, d, f)
        return
    if isinstance(e, N.AnonymousFunction):
        func(e.args, e.body, env, d, f); return
    if isinstance(e, N.Table):
        for fld in e.fields:
            if getattr(fld, 'between_brackets', False): expr(fld.key, env, d, f)
            elif not isinstance(fld.key, N.Name): expr(fld.key, env, d, f)
            expr(fld.value, env, d, f)
        return
    if isinstance(e, (N.String, N.Number, N.Nil, N.TrueExpr, N.FalseExpr, N.Varargs)): return
    if isinstance(e, N.Block): walk(e, env, d, f); return
    # operators and anything else: walk child attributes
    if not hasattr(e, '__dict__'): return
    for k, v in vars(e).items():
        if k.startswith('_') or k in ('comments', 'first_token', 'last_token', 'line', 'start_char', 'stop_char'): continue
        if isinstance(v, N.Node) or isinstance(v, list): 
            if isinstance(v, N.Block): walk(v, env, d, f)
            elif isinstance(v, list): 
                for x in v:
                    if isinstance(x, N.Node): (stmt if isinstance(x, N.Statement) else expr)(x, env, d, f)
            elif isinstance(v, N.Statement): stmt(v, env, d, f)
            else: expr(v, env, d, f)

for path in sys.argv[1:]:
    src = rewrite(open(path, encoding='latin-1').read())
    try:
        tree = ast.parse(src)
    except Exception as ex:
        print('PARSE FAIL', path, str(ex)[:200]); continue
    walk(tree.body, {}, 0, path)

seen = set()
for f, l, n in hits:
    if (f, l, n) in seen: continue
    seen.add((f, l, n))
    print('%s:%s captures loop variable %s' % (f, l, n))
print('hits', len(seen))
