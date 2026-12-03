"""Copy the training content into www/ and add the phone layout and print bridge."""
import os
here=os.path.dirname(os.path.abspath(__file__))
src=os.path.join(here,'content','training.html')
s=open(src,encoding='utf-8').read()
shim=open(os.path.join(here,'shim.js'),encoding='utf-8').read()
i=s.rindex('</body>')
css=open(os.path.join(here,'app.css'),encoding='utf-8').read()
j=s.index('</head>');s=s[:j]+'<style id="app-css">\n'+css+'\n</style>\n'+s[j:]
i=s.rindex('</body>')
s=s[:i]+'<script>\n'+shim+'\n</script>\n'+s[i:]
os.makedirs(os.path.join(here,'www'),exist_ok=True)
open(os.path.join(here,'www','index.html'),'w',encoding='utf-8').write(s)
print('www/index.html',len(s))
