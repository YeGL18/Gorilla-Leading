/* Product copy is translated locally. No third-party translation request. */
(() => {
  const boot=()=>{
  const {source:rows,translations,catalog}=window.gorillaLocaleCopy;
  const dictionary=new Map(rows.map(([source],i)=>[source,Object.fromEntries(catalog.map(([id])=>[id,translations[id][i]]))]));
  const supported=catalog.map(([id])=>id);
  const textNodes=new Map(),attributes=[];
  const product=!!document.querySelector('.hero');
  const walker=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);
  while(walker.nextNode()){
    const n=walker.currentNode;
    if(n.parentElement.closest('script,style,[data-language-choice],[data-language-current]'))continue;
    if(!product&&n.parentElement.closest('main'))continue;
    if(dictionary.has(n.textContent.trim()))textNodes.set(n,n.textContent);
  }
  document.querySelectorAll('[aria-label],[alt]').forEach(el=>{
    for(const name of ['aria-label','alt']){const source=el.getAttribute(name);if(dictionary.has(source))attributes.push([el,name,source]);}
  });
  const sourceTitle=document.title;
  const t=(source,language)=>dictionary.get(source)?.[language]||source;
  const choices=[...document.querySelectorAll('[data-language-choice]')];
  const menu=document.querySelector('.language-menu');
  const apply=language=>{
    if(!supported.includes(language))language='en';
    document.dispatchEvent(new CustomEvent('gorilla:languagechange'));
    textNodes.forEach((source,node)=>{node.textContent=source.replace(source.trim(),t(source.trim(),language));});
    attributes.forEach(([el,name,source])=>el.setAttribute(name,t(source,language)));
    document.documentElement.lang=catalog.find(([id])=>id===language)[2];
    document.documentElement.dataset.language=language;
    if(!product)document.querySelector('main')?.setAttribute('lang',document.documentElement.dataset.documentLanguage||'zh-Hant');
    document.title=t(sourceTitle,language);
    document.querySelectorAll('[data-language-current]').forEach(el=>el.textContent=catalog.find(([id])=>id===language)[1]);
    choices.forEach(choice=>{if(choice.dataset.languageChoice===language)choice.setAttribute('aria-current','true');else choice.removeAttribute('aria-current');});
    try{localStorage.setItem('lt-lang',language);}catch{}
  };
  const normalize=value=>({'zh-Hant':'zh-hant','zh-Hans':'zh-hans'}[value]||value);
  let language=normalize(new URL(location.href).searchParams.get('lang'));
  if(!supported.includes(language))language=document.documentElement.dataset.defaultLanguage;
  if(!supported.includes(language)){try{language=normalize(localStorage.getItem('lt-lang'));}catch{}}
  if(!supported.includes(language)){
    const aliases={'zh-hk':'yue','zh-mo':'yue','yue':'yue','zh-tw':'zh-hant','zh-hant':'zh-hant','zh-cn':'zh-hans','zh-sg':'zh-hans','zh-hans':'zh-hans','zh':'zh-hans'};
    for(const raw of navigator.languages||[navigator.language]){
      const code=String(raw).toLowerCase();
      const id=/^zh.*-(hk|mo)$/.test(code)?'yue':aliases[code]||aliases[code.split('-').slice(0,2).join('-')]||code.split('-')[0];
      if(supported.includes(id)){language=id;break;}
    }
  }
  apply(language||'en');
  choices.forEach(choice=>choice.addEventListener('click',event=>{
    if(!product)return;
    event.preventDefault();
    const language=choice.dataset.languageChoice;
    apply(language);
    if(window.GorillaLanguageMenuV17)window.GorillaLanguageMenuV17.close(true);
    else{menu.open=false;menu.querySelector('summary').focus({preventScroll:true});}
    try{const url=new URL(location.href);url.searchParams.set('lang',language);history.replaceState(null,'',url);}catch{}
  }));
  document.addEventListener('click',event=>{if(menu?.open&&!menu.contains(event.target)&&!window.GorillaLanguageMenuV17?.panel.contains(event.target)){if(window.GorillaLanguageMenuV17)window.GorillaLanguageMenuV17.close();else menu.open=false;}});
  document.addEventListener('keydown',event=>{if(event.key==='Escape'&&menu?.open){if(window.GorillaLanguageMenuV17)window.GorillaLanguageMenuV17.close(true);else{menu.open=false;menu.querySelector('summary').focus({preventScroll:true});}}});
  window.gorillaI18n={t:source=>t(source,document.documentElement.dataset.language)};
  };
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
