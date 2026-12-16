/* Stockage local de l'appli (remplace la base de Claude). */
(function(){
  const K="mesrecettes:";const L={col:{},doc:{}};
  const read=k=>{try{return JSON.parse(localStorage.getItem(K+k))}catch(_){return null}};
  const write=(k,v)=>{if(v===undefined)localStorage.removeItem(K+k);else localStorage.setItem(K+k,JSON.stringify(v))};
  const snapDoc=(id,d)=>({id,exists:d!=null,data:()=>d==null?undefined:JSON.parse(JSON.stringify(d)),metadata:{fromCache:false}});
  const colData=p=>read("col:"+p)||{};
  const emitCol=p=>{const m=colData(p);(L.col[p]||[]).forEach(cb=>cb({docs:Object.keys(m).map(id=>snapDoc(id,m[id])),metadata:{fromCache:false}}))};
  const emitDoc=p=>{(L.doc[p]||[]).forEach(cb=>cb(snapDoc(p.split("/").pop(),read("doc:"+p))))};
  window.__store={emitCol,emitDoc,colData,read,write};
  const ready=(async()=>{
    if(!read("seeded")){
      try{const r=await fetch("recettes.json");const j=await r.json();write("col:recettes",j);write("seeded",1)}catch(e){console.warn(e)}
    }
  })();
  const db={
    collection:p=>({
      onSnapshot:(cb,err)=>{(L.col[p]=L.col[p]||[]).push(cb);ready.then(()=>emitCol(p));return()=>{L.col[p]=L.col[p].filter(x=>x!==cb)}},
      doc:id=>({
        set:async d=>{const m=colData(p);m[id]=JSON.parse(JSON.stringify(d));write("col:"+p,m);emitCol(p)},
        delete:async()=>{const m=colData(p);delete m[id];write("col:"+p,m);emitCol(p)}
      })
    }),
    doc:p=>({
      onSnapshot:(cb,err)=>{(L.doc[p]=L.doc[p]||[]).push(cb);ready.then(()=>cb(snapDoc(p.split("/").pop(),read("doc:"+p))));return()=>{L.doc[p]=L.doc[p].filter(x=>x!==cb)}},
      set:async d=>{write("doc:"+p,JSON.parse(JSON.stringify(d)));emitDoc(p)}
    })
  };
  window.claude={use:async n=>{if(n==="db")return db;throw new Error("indisponible")}};
  if("serviceWorker" in navigator)addEventListener("load",()=>navigator.serviceWorker.register("sw.js").catch(()=>{}));
})();
