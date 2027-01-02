#!/usr/bin/env python3
"""test_newer.py: takes the script that engine.m puts into every page, and lets Node run it in a made-up window without the newer functions."""
import re,subprocess,ast,os,sys
s=open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'engine.m')).read(); i=s.index('static const char newer[]'); j=s.index('})(window)";',i)+12
t=''.join(ast.literal_eval(m) for m in re.findall(r'"(?:[^"\\]|\\.)*"',re.sub(r'(?m)^\s*//.*$','',s[i:j])))
pre="""var seen=[],docs={},window={innerWidth:320,innerHeight:400,addEventListener(){}},document={addEventListener(n,f){docs[n]=f},documentElement:{contains:()=>true},querySelector:()=>null};
for(const [o,n] of [[Object,'entries'],[Object,'values'],[Object,'fromEntries'],[Array.prototype,'flat'],[Array.prototype,'flatMap'],[Array.prototype,'at'],[String.prototype,'padStart'],[String.prototype,'replaceAll'],[Promise.prototype,'finally'],[Promise,'allSettled']])delete o[n];
"""
post="""
;const is=(a,b)=>{if(JSON.stringify(a)!==JSON.stringify(b)){console.error('wanted',b,'got',a);process.exit(1)}};
is(Object.entries({a:1,b:2}),[['a',1],['b',2]]);is(Object.values({a:1}),[1]);is(Object.fromEntries([['a',1]]),{a:1});is([1,[2,[3]]].flat(),[1,2,[3]]);is([1,[2,[3]]].flat(9),[1,2,3]);is([1,2].flatMap(x=>[x,x]),[1,1,2,2]);is([1,2].at(-1),2);is('5'.padStart(3,'0'),'005');is('a.a'.replaceAll('.','-'),'a-a');
let top=1000;const e={getBoundingClientRect:()=>({left:0,top,right:100,bottom:top+50,width:100,height:50}),getClientRects:()=>[1]};
const o=new window.IntersectionObserver(l=>l.forEach(x=>seen.push([x.isIntersecting,x.intersectionRatio])),{rootMargin:'10px 0px'});o.observe(e);
setTimeout(()=>{is(seen,[[false,0]]);top=375},250);setTimeout(()=>{is(seen,[[false,0],[true,.7]]);o.disconnect();top=5000},1100);setTimeout(()=>{is(seen.length,2);docs.DOMContentLoaded();Promise.allSettled([1,Promise.reject(2)]).then(r=>{is(r.map(x=>x.status),['fulfilled','rejected']);return Promise.resolve(3).finally(()=>{})}).then(v=>{is(v,3);console.log('newer: all right');process.exit(0)})},2000);
"""
sys.exit(subprocess.run(['node','-e',pre+t+post],timeout=30).returncode)
