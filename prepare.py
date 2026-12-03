"""Build www/index.html: the phone app shell plus the 17 training modules from content/training.html."""
import os,re,json
here=os.path.dirname(os.path.abspath(__file__))
src=open(os.path.join(here,'content','training.html'),encoding='utf-8').read()
def between(a,b,start=0):
    i=src.index(a,start)+len(a);return src[i:src.index(b,i)]
meta=between('var META=',';\nvar ')
lvt=re.search(r'LVT=(\{.*?\});',src).group(1)
idx=between('var IDX=',';\nvar MODS')
mods=between('var MODS=[\n','\n];')
shell=open(os.path.join(here,'shell.html'),encoding='utf-8').read()
css=open(os.path.join(here,'reader.css'),encoding='utf-8').read()
shim=open(os.path.join(here,'shim.js'),encoding='utf-8').read()
out=(shell.replace('@@META@@',meta).replace('@@LVT@@',lvt).replace('@@IDX@@',idx)
     .replace('@@MODCSS@@',json.dumps(css)).replace('@@MODS@@',mods))
i=out.rindex('</body>');out=out[:i]+'<script>\n'+shim+'\n</script>\n'+out[i:]
os.makedirs(os.path.join(here,'www'),exist_ok=True)
open(os.path.join(here,'www','index.html'),'w',encoding='utf-8').write(out)
print('www/index.html',len(out))
