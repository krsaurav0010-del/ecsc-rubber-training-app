/* App: send print requests to Android's print service (Save as PDF). */
(function(){
  function makePrint(win){
    return function(){
      if(!window.AndroidPrint){return;}
      var d=win.document;
      try{win.dispatchEvent(new Event('beforeprint'));}catch(e){}
      var clone=d.documentElement.cloneNode(true);
      var sc=d.querySelectorAll('canvas'),dc=clone.querySelectorAll('canvas');
      for(var i=0;i<sc.length&&i<dc.length;i++){var img=d.createElement('img');try{img.src=sc[i].toDataURL('image/png');}catch(e){}
        img.style.width=(sc[i].clientWidth||sc[i].width)+'px';img.style.maxWidth='100%';dc[i].parentNode.replaceChild(img,dc[i]);}
      var si=d.querySelectorAll('input,select,textarea'),ci=clone.querySelectorAll('input,select,textarea');
      for(var j=0;j<si.length&&j<ci.length;j++){var a=si[j],b=ci[j];
        if(a.tagName==='SELECT'){for(var k=0;k<b.options.length;k++){if(k===a.selectedIndex)b.options[k].setAttribute('selected','');else b.options[k].removeAttribute('selected');}}
        else if(a.type==='checkbox'||a.type==='radio'){if(a.checked)b.setAttribute('checked','');else b.removeAttribute('checked');}
        else if(a.tagName==='TEXTAREA'){b.textContent=a.value;} else {b.setAttribute('value',a.value);}}
      var s=clone.querySelectorAll('script,iframe,#app-reader-css');for(var m=0;m<s.length;m++)s[m].parentNode.removeChild(s[m]);
      var html='<!DOCTYPE html>'+clone.outerHTML;
      try{win.dispatchEvent(new Event('afterprint'));}catch(e){}
      AndroidPrint.printHtml(html,(d.title||'Rubber Technology Training').replace(/[^\w .-]/g,' '));
    };
  }
  window.print=makePrint(window);
  window.__hookPrint=function(w){try{w.print=makePrint(w);}catch(e){}};
})();
