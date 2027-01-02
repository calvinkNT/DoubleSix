#!/usr/bin/env python3
"""stub.py ARCH OBJECT OUTDIR: library stubs for what an object needs, so that nothing of Apple's is needed to link it."""
import subprocess,sys,re,os
a,o,d=sys.argv[1:4]; nm=lambda f:subprocess.run([*os.environ.get('NM','llvm-nm').split(),f,*o.split(',')],capture_output=True,text=True,check=True).stdout.splitlines()
have={l.split()[-1] for l in nm('-g') if len(l.split())==3 and l.split()[1]!='U'}; u=sorted({l.split()[-1] for l in nm('-g') if len(l.split())==2 and l.split()[0]=='U'}-have|{'dyld_stub_binder'})
if any(x.startswith('_objc_msgSend$') for x in u): sys.exit('selector stubs: iOS 10 does not have them (-fno-objc-msgsend-selector-stubs)')
F='/System/Library/Frameworks/'; L=[*([('Foundation',F+'Foundation.framework/Foundation',r'_OBJC_(META)?CLASS_\$_NS(CharacterSet|Error|Number|URLConnection)$')] if a=='armv7s' else []),('CydiaSubstrate','/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate',r'_MSHook'),('Security',F+'Security.framework/Security',r'_(k?Sec[A-Z]|SSL[A-Z])'),('CFNetwork',F+'CFNetwork.framework/CFNetwork',r'_(k?CF(HTTP|Network)|CFReadStreamCreateForHTTP|kCFStream(PropertyHTTP|PropertySSL|SSL|ErrorDomainSSL))'),('UIKit',F+'UIKit.framework/UIKit',r'_(UI|OBJC_(META)?CLASS_\$_(UI|NSIndexPath))|_NSStringFromCG'),('QuartzCore',F+'QuartzCore.framework/QuartzCore',r'_(CA|kCA|OBJC_CLASS_\$_CA)'),('CoreGraphics',F+'CoreGraphics.framework/CoreGraphics',r'_k?CG'),
 ('Foundation',F+'Foundation.framework/Foundation',r'_(OBJC_(META)?CLASS_\$_NS(URL(Protocol|Cache|Request|Response)?|MutableURLRequest|HTTP\w+|FileManager|Thread|Bundle|Notification\w+|UserDefaults|String|MutableString|FileHandle|RegularExpression|Pro\w+|Scanner|KeyedUnarchiver|KeyedArchiver|JSON\w+)$|NS[A-Z])'),
 ('CoreFoundation',F+'CoreFoundation.framework/CoreFoundation',r'_(_*k?CF|OBJC_(META)?CLASS_\$_NS|__NS|objc_(foreach)|NS)|___CF'),('z','/usr/lib/libz.1.dylib',r'_(inflate|deflate|zlib|crc32|adler)'),('objc','/usr/lib/libobjc.A.dylib',r'___objc_personality_v0|_(objc_|class_|sel_|object_|method_|protocol_|_objc|OBJC_)|__objc'),('System','/usr/lib/libSystem.B.dylib',r'')]
g={}
for s in u: g.setdefault(next(n for n,_,r in L if re.match(r,s)),[]).append(s)
for n,p,_ in L:
    if n in g: open(f'{d}/{n}.tbd','w').write(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ {a}-ios ]\ninstall-name: {p}\nexports:\n  - targets: [ {a}-ios ]\n    symbols: [ {', '.join(repr(x) for x in g[n])} ]\n...\n")
