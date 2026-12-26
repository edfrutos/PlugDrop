"""Genera PlugDrop/Credits.rtf, que macOS muestra en «Acerca de PlugDrop».

Ejecútalo desde la raíz al cambiar las dependencias, después de `swift build` en DownloaderKit.
"""
import re
from pathlib import Path
root=Path('.'); c=root/'DownloaderKit/.build/checkouts'
def esc(t):
    o=''
    for ch in t:
        if ch in '\\{}': o+='\\'+ch
        elif ch=='\n': o+='\\line\n'
        elif ord(ch)<128: o+=ch
        else: o+=''.join('\\u%d?'%(u-65536 if u>32767 else u) for u in [int.from_bytes(ch.encode('utf-16-le')[i:i+2],'little') for i in range(0,len(ch.encode('utf-16-le')),2)])
    return o
out=[]
def h(t): out.append('{\\b '+esc(t)+'}\\par\\par\n')
def p(t): out.append(esc(t.strip())+'\\par\\par\n')
def comment(f): return re.sub(r'^ ?\* ?','',re.search(r'\n/\*\n(.*?)\*/',f.read_text(),re.S)[1],flags=re.M)
p('Código abierto bajo licencia MIT: https://github.com/edfrutos/PlugDrop\n\nPlugDrop no está afiliada a WordPress ni a la WordPress Foundation.')
h('Software de terceros')
names=sorted(d.name for d in c.iterdir())
p('De Apple, con licencia Apache 2.0: '+', '.join(names)+'.\nDe OpenSSH y OpenBSD: Blowfish y bcrypt.\nswift-crypto incluye código de BoringSSL (Google).')
for n in names:
    f=c/n/'NOTICE.txt'
    if f.exists(): h('Aviso de '+n); p(f.read_text())
h('Blowfish'); p(comment(root/'DownloaderKit/Sources/CBcrypt/blowfish.c'))
h('bcrypt'); p(comment(root/'DownloaderKit/Sources/CBcrypt/bcrypt.c'))
h('Apache License 2.0'); p((c/'swift-crypto/LICENSE.txt').read_text())
(root/'PlugDrop/Credits.rtf').write_text('{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs20\n'+''.join(out)+'}\n')
