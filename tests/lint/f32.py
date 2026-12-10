# Rewrites Lua (5.1 syntax, after fa2lua) so every arithmetic result and every number literal
# that a 32-bit float cannot hold is rounded the way FA's Lua rounds it (lua_Number is a
# 4-byte float there). __F32 is defined by the test harness (fa_strict.lua).
#   python3 f32.py in.lua > out.lua
import sys
from luaparser import ast, astnodes as N

ARITH = (N.AddOp, N.SubOp, N.MultOp, N.FloatDivOp, N.ModOp, N.ExpoOp, N.UMinusOp)
SKIP = {'comments', 'first_token', 'last_token', 'line', 'start_char', 'stop_char', 'parent', 'wrapped', 'display_name'}

def wrap(e):
    c = N.Call(N.Name('__F32'), [e])
    return c

def needs_literal(n):
    v = n.n
    if isinstance(v, float) and not v.is_integer(): return True
    return abs(v) > 16777216

def xf(node):
    if isinstance(node, list):
        return [xf(x) for x in node]
    if not isinstance(node, N.Node):
        return node
    # the printer puts a comment before a table field's comma; comments are not needed here
    if hasattr(node, 'comments'):
        node.comments = []
    for k, v in list(vars(node).items()):
        if k.startswith('_') or k in SKIP:
            continue
        if isinstance(v, (N.Node, list)):
            setattr(node, k, xf(v))
    if isinstance(node, ARITH):
        return wrap(node)
    if isinstance(node, N.Number) and needs_literal(node):
        return wrap(node)
    return node

src = open(sys.argv[1], encoding='latin-1').read()
tree = ast.parse(src)
tree = xf(tree)
print(ast.to_lua_source(tree))
